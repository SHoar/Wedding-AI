import { useEffect, useRef } from "react";
import { createConsumer } from "@rails/actioncable";

const POLL_MS = 2000;
const RUN_TIMEOUT_MS = 90_000;
const MAX_CONSECUTIVE_POLL_FAILURES = 5;

function cableUrl(token) {
  const configured = import.meta.env.VITE_ACTION_CABLE_URL || "";
  const base = configured || getRelativeCableBase();
  const separator = base.includes("?") ? "&" : "?";
  return `${base}${separator}token=${encodeURIComponent(token)}`;
}

function getRelativeCableBase() {
  if (typeof window === "undefined") return "/cable";
  const scheme = window.location.protocol === "https:" ? "wss:" : "ws:";
  return `${scheme}//${window.location.host}/cable`;
}

function deltaFromEvent(data) {
  if (data?.type !== "token.delta") return null;
  return data.content ?? data.text ?? data.delta ?? null;
}

/**
 * Subscribe to AiAskRunChannel and poll GET ask_jobs as backup while runId is set.
 */
export function useAskRunCable({
  weddingId,
  runId,
  token,
  getAskJob,
  onDelta,
  onProgress,
  onComplete,
  onFailed,
}) {
  const handlersRef = useRef({ onDelta, onProgress, onComplete, onFailed });
  handlersRef.current = { onDelta, onProgress, onComplete, onFailed };

  useEffect(() => {
    if (!runId || !token || !weddingId || !getAskJob) return undefined;

    let cancelled = false;
    let settled = false;
    let pollId = null;
    let timeoutId = null;
    let consecutivePollFailures = 0;

    const stopWatching = () => {
      if (timeoutId) {
        clearTimeout(timeoutId);
        timeoutId = null;
      }
      if (pollId) {
        clearInterval(pollId);
        pollId = null;
      }
    };

    const failRun = (message, data = {}) => {
      if (cancelled || settled) return;
      settled = true;
      stopWatching();
      handlersRef.current.onFailed?.(new Error(message), data);
    };

    const settleSuccess = (answer, data) => {
      if (cancelled || settled) return;
      settled = true;
      stopWatching();
      handlersRef.current.onComplete?.(answer, data);
    };

    const consumer = createConsumer(cableUrl(token));
    const subscription = consumer.subscriptions.create(
      { channel: "AiAskRunChannel", run_id: runId },
      {
        received(data) {
          if (cancelled || settled) return;
          const delta = deltaFromEvent(data);
          if (delta) {
            handlersRef.current.onDelta?.(delta);
            return;
          }
          if (data?.type === "run.completed") {
            settleSuccess(data.answer ?? "", data);
            return;
          }
          if (data?.type === "run.failed") {
            failRun(data.error || "Ask run failed", data);
            return;
          }
          if (data?.message) {
            handlersRef.current.onProgress?.(data.message, data);
          }
        },
      }
    );

    const applySnapshot = (snapshot) => {
      if (cancelled || settled || !snapshot) return;
      if (snapshot.status === "completed") {
        settleSuccess(
          snapshot.answer || "The AI did not return an answer.",
          snapshot
        );
      } else if (snapshot.status === "failed") {
        failRun(snapshot.error || "Ask run failed", snapshot);
      }
    };

    const poll = async () => {
      if (cancelled || settled) return;
      try {
        const snapshot = await getAskJob(weddingId, runId);
        consecutivePollFailures = 0;
        applySnapshot(snapshot);
      } catch (_) {
        consecutivePollFailures += 1;
        if (consecutivePollFailures >= MAX_CONSECUTIVE_POLL_FAILURES) {
          failRun("Ask job polling failed", { reason: "poll_exhausted" });
        }
      }
    };

    timeoutId = setTimeout(() => {
      failRun("Ask run timed out", { reason: "timeout" });
    }, RUN_TIMEOUT_MS);

    poll();
    pollId = setInterval(poll, POLL_MS);

    return () => {
      cancelled = true;
      stopWatching();
      subscription?.unsubscribe();
      consumer.disconnect();
    };
  }, [weddingId, runId, token, getAskJob]);
}