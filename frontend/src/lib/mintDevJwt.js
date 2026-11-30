import { http, errorMessageFrom } from "../api/client";
import { JWT_STORAGE_KEY } from "../constants/storage";

/** Decode JWT payload (client-side shape check only; no signature verify). */
export function decodeJwtPayload(token) {
  if (!token || typeof token !== "string") return null;
  const parts = token.split(".");
  if (parts.length < 2) return null;
  try {
    const base64 = parts[1].replace(/-/g, "+").replace(/_/g, "/");
    const padded = base64 + "=".repeat((4 - (base64.length % 4)) % 4);
    const json = atob(padded);
    return JSON.parse(json);
  } catch {
    return null;
  }
}

export function tokenCoversWedding(token, weddingId) {
  const payload = decodeJwtPayload(token);
  if (!payload) return false;
  const ids = Array.isArray(payload.wedding_ids)
    ? payload.wedding_ids.map((w) => Number(w))
    : [];
  const id = Number(weddingId);
  return Number.isInteger(id) && ids.includes(id);
}

/**
 * Development-only: mint a JWT for the given wedding and store in localStorage.
 * Remints when missing, malformed, or wedding_ids omits the active wedding.
 */
export async function ensureDevJwt(weddingId) {
  if (!import.meta.env.DEV) return;

  const id = Number(weddingId);
  if (!Number.isInteger(id) || id <= 0) return;

  const existing = localStorage.getItem(JWT_STORAGE_KEY);
  if (existing && tokenCoversWedding(existing, id)) return;

  try {
    const res = await http.post("/api/dev/token", { wedding_id: id });
    const token = res.data?.token;
    if (token) {
      localStorage.setItem(JWT_STORAGE_KEY, token);
    }
  } catch (error) {
    console.warn(
      "Dev JWT mint failed:",
      errorMessageFrom(error, "unable to mint dev token")
    );
  }
}