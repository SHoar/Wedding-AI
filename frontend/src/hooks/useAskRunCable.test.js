import { renderHook, act } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { useAskRunCable } from "./useAskRunCable";

const mockUnsubscribe = vi.fn();
const mockDisconnect = vi.fn();

vi.mock("@rails/actioncable", () => ({
  createConsumer: vi.fn(() => ({
    subscriptions: {
      create: vi.fn(() => ({ unsubscribe: mockUnsubscribe })),
    },
    disconnect: mockDisconnect,
  })),
}));

describe("useAskRunCable", () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.clearAllMocks();
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it("invokes onFailed after 90s without terminal status", async () => {
    const getAskJob = vi.fn().mockResolvedValue({ status: "running" });
    const onFailed = vi.fn();

    renderHook(() =>
      useAskRunCable({
        weddingId: 1,
        runId: "run-1",
        token: "tok",
        getAskJob,
        onFailed,
      })
    );

    await act(async () => {
      await Promise.resolve();
    });

    await act(async () => {
      vi.advanceTimersByTime(90_000);
    });

    expect(onFailed).toHaveBeenCalledTimes(1);
    expect(onFailed.mock.calls[0][0].message).toBe("Ask run timed out");
  });

  it("invokes onFailed after five consecutive poll errors", async () => {
    const getAskJob = vi.fn().mockRejectedValue(new Error("network"));
    const onFailed = vi.fn();

    renderHook(() =>
      useAskRunCable({
        weddingId: 1,
        runId: "run-2",
        token: "tok",
        getAskJob,
        onFailed,
      })
    );

    for (let i = 0; i < 5; i++) {
      await act(async () => {
        await Promise.resolve();
        vi.advanceTimersByTime(2_000);
      });
    }

    expect(onFailed).toHaveBeenCalledTimes(1);
    expect(onFailed.mock.calls[0][0].message).toBe("Ask job polling failed");
  });
});