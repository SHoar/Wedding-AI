# Task 10 Report

## fix: timeout ask-job Cable path to SSE fallback

### `useAskRunCable`

- **90s watchdog:** If a run never reaches `completed` or `failed` within 90 seconds, the hook calls the same `onFailed` path as `run.failed` (with `{ reason: "timeout" }`), so `AIQnAPage` can fall back to SSE/sync.
- **Poll exhaustion:** After **5 consecutive** `getAskJob` failures, invokes `onFailed` with `{ reason: "poll_exhausted" }`.
- Shared `failRun` / `settleSuccess` helpers stop polling and clear the timeout when a terminal state is reached.

### `ensureDevJwt`

- Decodes the stored JWT payload (base64 middle segment, no signature verify) and **remints** when `wedding_ids` does not include the active `weddingId`, or when no usable token is present (covers wedding switches).

### Tests

- `frontend/src/hooks/useAskRunCable.test.js` — timeout and consecutive poll failure → `onFailed`.
- `frontend/src/lib/mintDevJwt.test.js` — decode/coverage checks and remint when wedding id not in token.

### Verification

- `cd frontend && npm test` — 43 passed (15 files).