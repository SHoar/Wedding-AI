import { useEffect, useRef } from "react";
import { createConsumer } from "@rails/actioncable";

const POLL_MS = 2000;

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
            settled = true;
            handlersRef.current.onComplete?.(
              data.answer ?? "",
              data
            );
            return;
          }
          if (data?.type === "run.failed") {
            settled = true;
            handlersRef.current.onFailed?.(
              new Error(data.error || "Ask run failed"),
              data
            );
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
        settled = true;
        handlersRef.current.onComplete?.(
          snapshot.answer || "The AI did not return an answer.",
          snapshot
        );
      } else if (snapshot.status === "failed") {
        settled = true;
        handlersRef.current.onFailed?.(
          new Error(snapshot.error || "Ask run failed"),
          snapshot
        );
      }
    };

    const poll = async () => {
      if (cancelled || settled) return;
      try {
        const snapshot = await getAskJob(weddingId, runId);
        applySnapshot(snapshot);
      } catch (_) {
        // polling is best-effort backup
      }
    };

    poll();
    const pollId = setInterval(poll, POLL_MS);

    return () => {
      cancelled = true;
      clearInterval(pollId);
      subscription?.unsubscribe();
      consumer.disconnect();
    };
  }, [weddingId, runId, token, getAskJob]);
}