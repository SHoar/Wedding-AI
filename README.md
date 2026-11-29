# Wedding AI Dashboard

Full-stack wedding coordination system with:

- **React SPA** frontend (`frontend/`)
- **Rails API** backend (`backend/`)
- **Python AI microservice** (`ai_service/`) using **LangChain + PydanticAI + OpenAI `gpt-5-nano`**
- **PostgreSQL** for application data

## Architecture

```text
React (Vite SPA) --> Rails API (/api/*) --> PostgreSQL
                                |
                                +--> Python AI service (/ask)
                                       |- LangChain context summarization
                                       |- PydanticAI agent orchestration
                                       \- OpenAI gpt-5-nano
```

## Repository layout

```text
.
├── frontend/            # React dashboard (Vite, Tailwind, Router)
├── backend/             # Rails API-only application
├── ai_service/          # FastAPI + LangChain + PydanticAI service
├── deploy/k3d/          # Kubernetes manifests for local k3d
├── scripts/k3d-up.sh    # Create cluster, build/import images, apply manifests
└── docker-compose.yml   # Fallback local orchestration
```

## Local development (primary: k3d)

[k3d](https://k3d.io/) with [nip.io](https://nip.io/) is the primary way to run the full stack locally:

1. Copy secrets for the cluster (see `deploy/k3d/base/secret.yaml.example` → `secret.yaml`).
2. Set `OPENAI_API_KEY` in `deploy/k3d/base/secret.yaml` for AI Q&A.
3. Run:

   ```bash
   ./scripts/k3d-up.sh
   ```

4. Open **http://wedding.127.0.0.1.nip.io/** (Ingress routes `/` → frontend, `/api` and `/cable` → backend).

Images are built as `wedding-ai-{backend,ai-service,frontend}:local` and imported into k3d with `imagePullPolicy: Never`.

## API endpoints consumed by frontend

- `GET /api/weddings`
- `GET /api/guests`
- `POST /api/guests`
- `GET /api/tasks`
- `POST /api/tasks`
- `PATCH /api/tasks/:id`
- `GET /api/weddings/:wedding_id/guestbook_entries`
- `GET /api/guestbook_entries` (fallback path)
- `POST /api/guestbook_entries`
- `POST /api/weddings/:wedding_id/ask`

## Docker Compose (fallback)

Use Compose when you prefer a single `docker compose` workflow without Kubernetes.

1. Create env files:

   ```bash
   cp .env.example .env
   ```

2. Set `OPENAI_API_KEY` inside `.env`.

3. Build and run:

   ```bash
   docker compose up --build
   ```

4. Open:
   - Frontend: `http://localhost:8080`
   - Rails API: `http://localhost:3000`
   - AI service health: `http://localhost:8000/health`
   - Prometheus: `http://localhost:9090`
   - Redis: `localhost:6379` (no UI; used by backend and ai-service for caching)

   Redis (6379) and Prometheus (9090) also run for caching and metrics.

## Frontend API routing

- Default frontend API base URL is same-origin: `VITE_API_BASE_URL=/`
- Docker nginx proxies `/api/*`, `/up`, and `/cable` (WebSocket) to the Rails `backend` service
- Vite dev server proxies `/api/*` and `/up` to `VITE_API_PROXY_TARGET` (default `http://localhost:3000`)

## Backend pre-commit (lint + tests)

To run RuboCop and RSpec before each commit:

```bash
git config core.hooksPath .githooks
chmod +x .githooks/pre-commit
```

The hook runs `bundle exec rubocop` and `bundle exec rspec` in `backend/`. Requires Ruby 3.3+ and `bundle install` in `backend/`.

## Frontend auth stub

`frontend/src/hooks/useApi.js` includes JWT + cookie support:

- Reads `localStorage.getItem("wedding_jwt")`
- Sends `Authorization: Bearer <token>` when present
- Uses `withCredentials: true` for cookie-based auth