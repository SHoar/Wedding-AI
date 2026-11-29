import { http, errorMessageFrom } from "../api/client";
import { JWT_STORAGE_KEY } from "../constants/storage";

/**
 * Development-only: mint a JWT for the given wedding and store in localStorage.
 * No-op when a token is already present.
 */
export async function ensureDevJwt(weddingId) {
  if (!import.meta.env.DEV) return;
  if (localStorage.getItem(JWT_STORAGE_KEY)) return;

  const id = Number(weddingId);
  if (!Number.isInteger(id) || id <= 0) return;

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