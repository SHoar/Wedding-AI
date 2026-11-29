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
- **Backend**: Ruby on Rails API. Endpoints under `/api` for weddings, guests, guestbook entries, tasks, and `POST /api/weddings/:wedding_id/ask` for AI.
- **AI service**: FastAPI (Python) with LangChain and PydanticAI. Provides `POST /ask`; uses OpenAI for chat and embeddings, and a RAG knowledge base built from this `docs/` folder.

## How to run

**Primary (k3d):** From the project root, configure `deploy/k3d/base/secret.yaml` (see `secret.yaml.example`) and run `./scripts/k3d-up.sh`. Open http://wedding.127.0.0.1.nip.io/ — Traefik Ingress serves the app on one host (`/` → frontend, `/api` and `/cable` → backend; AI stays internal at `ai-service:8000`).

**Fallback (Docker Compose):**

```bash
# Ensure .env has OPENAI_API_KEY
docker compose up --build
```

- Frontend: http://localhost:8080
- Backend API: http://localhost:3000
- AI service: http://localhost:8000

Redis (port 6379) and Prometheus (http://localhost:9090) also run for caching and metrics.

Local development: run backend (Rails), frontend (Vite), and ai_service (uvicorn) separately; see each component’s README.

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
