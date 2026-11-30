# Wedding AI Dashboard

Full-stack wedding coordination system with:

- **React SPA** frontend (`frontend/`)
- **Rails API** backend (`backend/`)
- **Python AI microservice** (`ai_service/`) using **LangChain + PydanticAI**
- **PostgreSQL** for application data
- **OpenAI primary**, **Ollama failover** (`gemma3:4b` + `nomic-embed-text`) when the API key is missing or OpenAI returns 429/402/quota errors

## Architecture

```text
React (Vite SPA) --> Rails API (/api/*) --> PostgreSQL
                      |       |
                      |       +--> Sidekiq --> AI service POST /runs
                      +--> ActionCable (ask job progress)
AI service:
  OpenAI chat + embeddings  --(quota/missing key)-->  host Ollama
```

## Repository layout

```text
.
├── frontend/            # React dashboard (Vite, Tailwind, Router)
├── backend/             # Rails API-only application
├── ai_service/          # FastAPI + LangChain + PydanticAI service
├── deploy/k3d/          # Kubernetes manifests for local k3d
├── scripts/             # k3d-up.sh, k3d-down.sh
├── justfile             # Task runner (`just` / `just --list`)
└── docker-compose.yml   # Fallback local orchestration
```

## Prerequisites

- [Docker Desktop](https://www.docker.com/products/docker-desktop/)
- [k3d](https://k3d.io/) and `kubectl`
- [just](https://github.com/casey/just) — `brew install just`
- Optional (OpenAI outages): [Ollama](https://ollama.com/) on the Mac with `just ollama-pull`

## Local development (primary: k3d)

1. Copy secrets once:

   ```bash
   just k3d-secrets
   # edit deploy/k3d/base/secret.yaml — set OPENAI_API_KEY and AI_INTERNAL_TOKEN
   ```

2. Bring the cluster up (build images, import, apply, wait for rollouts):

   ```bash
   just k3d-up
   ```

3. Open **http://wedding.127.0.0.1.nip.io/**  
   Ingress: `/` → frontend, `/api` and `/cable` → backend. AI stays ClusterIP (`ai-service:8000`).

4. Tear down when done:

   ```bash
   just k3d-down
   ```

Images are built as `wedding-ai-{backend,ai-service,frontend}:local` with `imagePullPolicy: Never`.

### Useful `just` recipes

| Recipe | What it does |
|--------|----------------|
| `just` / `just --list` | List recipes |
| `just k3d-up` | Create/start cluster, build+import, apply manifests |
| `just k3d-down` | Delete the `wedding-ai` cluster |
| `just k3d-stop` / `just k3d-start` | Pause/resume without deleting |
| `just k3d-apply` | Re-apply manifests only |
| `just k3d-rebuild` | Rebuild images, import, restart deployments |
| `just k3d-status` | Pods / services / ingress |
| `just k3d-logs ai-service` | Tail a deployment’s logs |
| `just k3d-secrets` | Copy `secret.yaml.example` if missing |
| `just ollama-pull` | Pull `gemma3:4b` + `nomic-embed-text` |
| `just ollama-ps` | Show models loaded in Ollama |
| `just smoke` | Hit `/up`, mint a dev JWT, print AI `/health` |
| `just compose-up` / `just compose-down` | Docker Compose fallback stack |
| `just test` | AI pytest + backend RSpec + frontend Vitest |

Override the cluster name with `K3D_CLUSTER_NAME` (default `wedding-ai`).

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
- `POST /api/weddings/:wedding_id/ask` (sync / SSE fallback)
- `POST/GET /api/weddings/:wedding_id/ask_jobs` (async job path)

## Docker Compose (fallback)

Use Compose when you prefer a single `docker compose` workflow without Kubernetes.

```bash
cp .env.example .env   # set OPENAI_API_KEY
just compose-up
```

- Frontend: `http://localhost:8080`
- Rails API: `http://localhost:3000`
- AI health: `http://localhost:8000/health`
- Prometheus: `http://localhost:9090`
- Redis: `localhost:6379`

## Frontend API routing

- Default frontend API base URL is same-origin: `VITE_API_BASE_URL=/`
- Docker/k3d nginx proxies `/api/*`, `/up`, and `/cable` (WebSocket) to Rails
- Vite dev server proxies `/api/*` and `/up` to `VITE_API_PROXY_TARGET` (default `http://localhost:3000`)

## Backend pre-commit (lint + tests)

```bash
git config core.hooksPath .githooks
chmod +x .githooks/pre-commit
```

The hook runs `bundle exec rubocop` and `bundle exec rspec` in `backend/`. Requires Ruby 3.3+ and `bundle install` in `backend/`.

## Docs

More detail (async ask path, page tutorials, Ollama failover): [`docs/README.md`](docs/README.md).

## Frontend auth stub

`frontend/src/hooks/useApi.js` includes JWT + cookie support:

- Reads `localStorage.getItem("wedding_jwt")`
- Sends `Authorization: Bearer <token>` when present
- Uses `withCredentials: true` for cookie-based auth
