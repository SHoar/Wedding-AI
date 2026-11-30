import { beforeEach, describe, expect, it, vi } from "vitest";
import { JWT_STORAGE_KEY } from "../constants/storage";
import {
  decodeJwtPayload,
  ensureDevJwt,
  tokenCoversWedding,
} from "./mintDevJwt";

const mockPost = vi.hoisted(() => vi.fn());

vi.mock("../api/client", () => ({
  http: { post: mockPost },
  errorMessageFrom: (_e, fallback) => fallback,
}));

function fakeJwt(payload) {
  const header = btoa(JSON.stringify({ alg: "none" }));
  const body = btoa(JSON.stringify(payload))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
  return `${header}.${body}.sig`;
}

describe("mintDevJwt", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    localStorage.clear();
  });

  it("decodeJwtPayload reads wedding_ids", () => {
    const token = fakeJwt({ wedding_ids: [2, 3] });
    expect(decodeJwtPayload(token)).toMatchObject({ wedding_ids: [2, 3] });
    expect(tokenCoversWedding(token, 2)).toBe(true);
    expect(tokenCoversWedding(token, 99)).toBe(false);
  });

  it("ensureDevJwt remints when wedding_ids omit active wedding", async () => {
    localStorage.setItem(JWT_STORAGE_KEY, fakeJwt({ wedding_ids: [1] }));
    mockPost.mockResolvedValueOnce({
      data: { token: fakeJwt({ wedding_ids: [2] }) },
    });

    await ensureDevJwt(2);

    expect(mockPost).toHaveBeenCalledWith("/api/dev/token", { wedding_id: 2 });
    expect(localStorage.getItem(JWT_STORAGE_KEY)).toContain(
      fakeJwt({ wedding_ids: [2] }).split(".")[1]
    );
  });

  it("ensureDevJwt skips mint when token already covers wedding", async () => {
    localStorage.setItem(JWT_STORAGE_KEY, fakeJwt({ wedding_ids: [5] }));

    await ensureDevJwt(5);

    expect(mockPost).not.toHaveBeenCalled();
  });
});