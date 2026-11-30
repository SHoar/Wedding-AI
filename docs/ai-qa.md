# AI Q&A Page

The AI Q&A page lets you ask questions about your wedding. The AI uses your live data (wedding, guests, tasks, guestbook) plus documentation from this app to give concrete answers.

## What this page does

- **Ask Wedding AI**: A text area for your question and an “Ask AI” button. The answer appears below. Prompt suggestions are shown on the side (e.g. “What time should guests arrive?”, “Summarize dietary restrictions”, “Which tasks are still open?”).
- **Routing**: The question is sent for the **active wedding**. The page shows “Routing question to wedding id …” so you know which wedding’s data is used.

## What context is sent

When you ask a question, the backend loads the active wedding and then calls the AI service with:

- **Wedding**: id, name, date, venue name.
- **Guests**: list with name, email, phone, plus_one_count, dietary_notes.
- **Tasks**: list with title, status, priority.
- **Guestbook entries**: list with guest_name, message, is_public.

The AI service also retrieves relevant chunks from the **documentation** (the `docs/` Markdown files) using a RAG (retrieval-augmented generation) store. So answers can combine your live data with “how-to” info (e.g. how to add a guest, what the dashboard shows).

## How to ask good questions

- **Schedule**: “What time should guests arrive?” — AI can use timeline/venue context if provided.
- **Guests**: “Summarize dietary restrictions for catering.” — Uses guest dietary_notes.
- **Tasks**: “Which tasks are still open?” or “What’s left to do this week?” — Uses task list and status.
- **How-to**: “How do I add a guest?” or “Where do I manage tasks?” — RAG pulls from docs (guests.md, tasks.md, etc.).

## API flow (primary: async job + ActionCable)

On k3d and in the current frontend, questions use the **async job path** first. Sync `/ask` and SSE remain available as fallback.

1. **Mint JWT** (local k3d): `POST /api/dev/token` with `{ wedding_id }` → store `Authorization: Bearer <token>` (production uses your real auth issuer).
2. **Create run:** `POST /api/weddings/:wedding_id/ask_jobs` with `{ question }` and the JWT → **202** `{ "run_id", "status": "queued" }`.
3. **Subscribe:** WebSocket `GET /cable` with the same JWT; channel `AiAskRunChannel` streams `ai_ask_run_<run_id>` with progress and completion payloads from Redis.
4. **Worker:** Sidekiq `AiAskRunJob` loads the run, builds wedding context, and calls the AI service `POST /runs` (internal token, not exposed on Ingress).
5. **Poll / reconnect:** `GET /api/weddings/:wedding_id/ask_jobs/:run_id` returns `{ run_id, status, answer, error, updated_at }` if the client missed Cable events.
6. **UI:** The AI Q&A page shows progress updates from Cable and the final answer when `status` is `completed` (or an error when `failed`).

Type consistency across the stack:

- Run id: integer `AiAskRun#id` / JSON `run_id`
- Redis pub/sub channel: `ai_ask_run:<run_id>`
- ActionCable stream: `ai_ask_run_<run_id>`

### Fallback: sync ask (unchanged)

1. Frontend calls `POST /api/weddings/:wedding_id/ask` with `{ question }` (no job id).
2. Backend loads context and calls AI `POST /ask` synchronously.
3. Backend returns the answer text immediately.

Use this path when Cable is unavailable or for simpler local debugging.

### What the AI service does

For `/runs` (async) and `/ask` (sync), the service builds a context summary, retrieves relevant doc chunks (RAG), and generates an answer.

**LLM providers:** OpenAI is primary (`OPENAI_API_KEY`). If the key is missing or OpenAI returns **429 / 402 / insufficient quota**, the AI service falls back to local **Ollama** (`gemma3:4b` for chat by default, `nomic-embed-text` for embeddings) when `LLM_FALLBACK_ENABLED=true` (default). Override chat with `OLLAMA_CHAT_MODEL` (e.g. `gemma4:26b` on a high-RAM host). Host requirements: `ollama serve` with the configured models pulled. On k3d, `OLLAMA_BASE_URL` is `http://host.k3d.internal:11434`. Chroma uses a separate collection (`wedding_docs_ollama`) for Ollama embeddings so vectors never mix with OpenAI’s.

## Optional: docs-only questions

If the AI service exposes a separate endpoint (e.g. `POST /ask_docs`) that answers using only the documentation (no wedding/guests/tasks/guestbook), you can use it for pure “how-to” questions without sending live data. Check the ai_service README for availability and usage.
