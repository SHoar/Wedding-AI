# Wedding AI App — Documentation

Wedding AI is a wedding coordination dashboard that helps you manage guests, tasks, guestbook entries, and get answers from an AI assistant.

## What this app does

- **Dashboard**: Overview of guest counts, task completion, dietary requests, and a day-of timeline.
- **Guests**: Add and view guest records with contact info and dietary notes.
- **Guestbook**: Collect and display celebratory messages from guests (public or private).
- **Tasks**: Create and track wedding tasks with priority and status.
- **AI Q&A**: Ask questions about your wedding data; the AI uses your wedding, guests, tasks, and guestbook context plus app documentation to answer.

## Stack

- **Frontend**: React (Vite), React Router, Tailwind CSS. Runs at port 8080 when using Docker.
- **Backend**: Ruby on Rails API. Endpoints under `/api` for weddings, guests, guestbook entries, tasks, AI (`POST .../ask` sync fallback), and async jobs (`POST/GET .../ask_jobs`). JWT auth for jobs and ActionCable; Sidekiq workers call the internal AI service.
- **AI service**: FastAPI (Python) with LangChain and PydanticAI. Provides `POST /ask` and internal `POST /runs`. OpenAI is primary for chat/embeddings; on missing key or OpenAI 429/402/quota errors it falls back to host **Ollama** (`gemma3:4b` + `nomic-embed-text`; override chat with `OLLAMA_CHAT_MODEL`). RAG docs live in this `docs/` folder.

## How to run

Prefer the root [`justfile`](../justfile) (`brew install just`). Run `just --list` for every recipe.

**Primary (k3d):**

```bash
just k3d-secrets          # once — then edit deploy/k3d/base/secret.yaml
just k3d-up               # or: ./scripts/k3d-up.sh
# open http://wedding.127.0.0.1.nip.io/
just k3d-down             # or: ./scripts/k3d-down.sh
```

Traefik Ingress serves `/` → frontend, `/api` and `/cable` → backend; AI stays internal at `ai-service:8000`. For OpenAI credit outages, run `ollama serve` on the Mac and `just ollama-pull` (`gemma3:4b` + `nomic-embed-text`); the AI pod reaches Ollama via `host.k3d.internal:11434`.

**Fallback (Docker Compose):**

```bash
# Ensure .env has OPENAI_API_KEY
just compose-up           # or: docker compose up --build
```

- Frontend: http://localhost:8080
- Backend API: http://localhost:3000
- AI service: http://localhost:8000

Redis (port 6379) and Prometheus (http://localhost:9090) also run for caching and metrics.

Local development: run backend (Rails), frontend (Vite), and ai_service (uvicorn) separately; see each component’s README. Use `just test` for AI/backend/frontend suites.

### Phase 0–2 (k3d async ask path)

Phases 0–2 ship the **job + ActionCable** path on k3d without replacing sync ask:

| Piece | Behavior |
|-------|----------|
| Ingress | `http://wedding.127.0.0.1.nip.io` — `/` → frontend, `/api` and `/cable` → backend |
| AI service | ClusterIP only (`ai-service:8000`); Rails/Sidekiq calls `POST /runs` with `X-Internal-Token` |
| Auth | HS256 JWT (`user_id`, `wedding_ids`, `roles`); dev mint: `POST /api/dev/token` |
| Async ask | `POST .../ask_jobs` → **202** `{ run_id }`; `GET .../ask_jobs/:id` for status snapshot |
| Progress | Redis `ai_ask_run:<run_id>` → `backend-relay` → Cable stream `ai_ask_run_<run_id>` |
| Frontend | AI Q&A prefers job + Cable; polls `GET ask_jobs/:id` on reconnect; falls back to SSE/sync `POST .../ask` |

**Smoke checks** (after `just k3d-up`):

```bash
just smoke
# or manually:
# curl -sS http://wedding.127.0.0.1.nip.io/up
# POST /api/dev/token → Bearer token
# POST /api/weddings/:wedding_id/ask_jobs with { "question": "..." }
# GET /api/weddings/:wedding_id/ask_jobs/:run_id (poll until completed/failed)
```

Set `OPENAI_API_KEY` in `deploy/k3d/base/secret.yaml` for OpenAI answers; with Ollama running, quota/missing-key failures fall back to `gemma3:4b`. Create (202) and Cable progress still work without a valid key.

**Phases 3–6** (LangGraph checkpoints, MCP read/write tools, default UX) are tracked in the async design spec and separate follow-on plans—not part of Phase 0–2.

## Architecture

- [Current AI/backend review](../ARCH_REVIEW_AND_IMPROVE.md) — sync ask path, RAG, caching.
- [Async / agentic design (2026-11-29)](superpowers/specs/2026-11-29-async-agentic-architecture-design.md) — LangGraph, ActionCable, MCP, k3d on `wedding.127.0.0.1.nip.io`.
- [Implementation plan Phases 0–2](superpowers/plans/2026-11-29-k3d-async-agentic-phase-0-2.md) — k3d, JWT `ask_jobs`, Sidekiq `/runs`, ActionCable.

## Page tutorials

- [Dashboard](dashboard.md) — Stats, timeline, guest status, recent guestbook.
- [Guests](guests.md) — Add a guest, guest list, API.
- [Guestbook](guestbook.md) — Sign guestbook, public/private entries, API.
- [Tasks](tasks.md) — Create task, list, status, priority, API.
- [AI Q&A](ai-qa.md) — How to ask, what context is sent, tips.
