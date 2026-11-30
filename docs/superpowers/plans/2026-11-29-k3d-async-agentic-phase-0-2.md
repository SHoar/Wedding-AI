# Async Agentic Phases 0–2 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver k3d hosting on `wedding.127.0.0.1.nip.io`, JWT-bound `AiAskRun` jobs, Sidekiq→Python `/runs`, and ActionCable progress with a frontend primary path—while keeping sync `/ask` and SSE as fallback.

**Architecture:** Rails owns auth, `AiAskRun`, Sidekiq enqueue, tool-bound wedding identity, and ActionCable. Python accepts `/runs`, runs the existing summarize+RAG+answer pipeline (LangGraph lands in a follow-on plan), and publishes progress to Redis for Rails to broadcast. Traefik Ingress on k3d exposes only frontend + backend (`/`, `/api`, `/cable`).

**Tech Stack:** k3d, Kustomize, Traefik Ingress, Rails  / Sidekiq / ActionCable / JWT (HS256), Redis, FastAPI, React (@rails/actioncable or fetch-based Cable consumer), existing LangChain + PydanticAI.

**Spec:** [docs/superpowers/specs/2026-11-29-async-agentic-architecture-design.md](../specs/2026-11-29-async-agentic-architecture-design.md)

**Follow-on plans (not this document):** Phase 3 LangGraph checkpoints; Phase 4 MCP read tools; Phase 5 gated writes; Phase 6 default-UX polish.

## Global Constraints

- Public host is exactly `wedding.127.0.0.1.nip.io` (HTTP, no TLS in this plan).
- Namespace is exactly `wedding-ai`.
- AI service and MCP remain ClusterIP-only (no Ingress).
- Model never supplies authoritative `wedding_id`; Rails stamps it on the run.
- Unauthorized wedding membership returns **403 Forbidden**.
- Missing/invalid JWT on `ask_jobs` and Cable subscribe returns **401**.
- Keep `POST /api/weddings/:id/ask` and `GET .../ask/stream` working unchanged.
- Docker Compose remains build/fallback only; verify on k3d.
- No Temporal; no Python wedding DB credentials.
- Commit after each task when the user has asked for commits (or when executing with explicit commit steps and user approval for git).

## File map

| Path | Responsibility |
|------|----------------|
| `deploy/k3d/**` | Kustomize base: namespace, Deployments, Services, Ingress, Secrets/ConfigMaps templates, bootstrap script |
| `scripts/k3d-up.sh` | Create cluster, build/import images, apply, print URL |
| `backend/Gemfile` | Add `sidekiq`, `jwt` |
| `backend/config/cable.yml` | Redis ActionCable adapter |
| `backend/config/sidekiq.yml` | Queues |
| `backend/config/routes.rb` | `ask_jobs`, mount Sidekiq (dev), Cable |
| `backend/app/models/ai_ask_run.rb` | Run persistence |
| `backend/db/migrate/*_create_ai_ask_runs.rb` | Schema |
| `backend/app/services/jwt_authenticator.rb` | Decode/verify HS256 JWT |
| `backend/app/controllers/concerns/authenticatable.rb` | `current_user` / membership helpers |
| `backend/app/controllers/api/ask_jobs_controller.rb` | Create/show runs |
| `backend/app/jobs/ai_ask_run_job.rb` | Sidekiq → AI `/runs` |
| `backend/app/channels/ai_ask_run_channel.rb` | Cable subscribe + authz |
| `backend/app/services/ai_run_progress_relay.rb` | Redis → Cable broadcast |
| `backend/app/services/ai_agent_client.rb` | Add `start_run` |
| `ai_service/app/main.py` | Add `POST /runs` |
| `ai_service/app/services/runs.py` | Run orchestration + Redis progress |
| `frontend/src/hooks/useApi.js` | `createAskJob`, `getAskJob` |
| `frontend/src/hooks/useAskRunCable.js` | Cable subscription helper |
| `frontend/src/pages/AIQnAPage.jsx` | Prefer job+Cable; fallback SSE/sync |
| `frontend/docker/nginx.conf` | Proxy `/cable` |
| `README.md` / `docs/README.md` | k3d as primary run path |

---

### Task 1: k3d bootstrap script and namespace

**Files:**
- Create: `scripts/k3d-up.sh`
- Create: `deploy/k3d/base/kustomization.yaml`
- Create: `deploy/k3d/base/namespace.yaml`
- Test: manual script dry-run (`bash -n`)

**Interfaces:**
- Consumes: existing Dockerfiles under `backend/`, `ai_service/`, `frontend/`
- Produces: cluster name `wedding-ai`, namespace `wedding-ai`, helper script entrypoint

- [ ] **Step 1: Write namespace manifest**

```yaml
# deploy/k3d/base/namespace.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: wedding-ai
```

- [ ] **Step 2: Write kustomization stub**

```yaml
# deploy/k3d/base/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: wedding-ai
resources:
  - namespace.yaml
```

- [ ] **Step 3: Write bootstrap script**

```bash
#!/usr/bin/env bash
# scripts/k3d-up.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CLUSTER="${K3D_CLUSTER_NAME:-wedding-ai}"
HOST="wedding.127.0.0.1.nip.io"

if ! command -v k3d >/dev/null; then
  echo "k3d is required" >&2
  exit 1
fi

if ! k3d cluster list | grep -q "^${CLUSTER} "; then
  k3d cluster create "$CLUSTER" \
    --api-port 6550 \
    -p "80:80@loadbalancer" \
    --agents 0
fi

kubectl config use-context "k3d-${CLUSTER}"
kubectl apply -k "${ROOT}/deploy/k3d/base"

echo "Cluster ready. After images/Ingress exist, open http://${HOST}/"
```

- [ ] **Step 4: Syntax-check script**

Run: `bash -n scripts/k3d-up.sh`  
Expected: no output, exit 0

- [ ] **Step 5: Commit**

```bash
git add scripts/k3d-up.sh deploy/k3d/base/namespace.yaml deploy/k3d/base/kustomization.yaml
git commit -m "chore: add k3d namespace and bootstrap script scaffold"
```

---

### Task 2: Postgres, Redis, and ConfigMap/Secret base manifests

**Files:**
- Create: `deploy/k3d/base/postgres.yaml`
- Create: `deploy/k3d/base/redis.yaml`
- Create: `deploy/k3d/base/configmap.yaml`
- Create: `deploy/k3d/base/secret.yaml.example`
- Create: `deploy/k3d/base/secret.yaml` (gitignored locally; document copy from example)
- Modify: `deploy/k3d/base/kustomization.yaml`
- Modify: `.gitignore` (ignore `deploy/k3d/base/secret.yaml` if not already)

**Interfaces:**
- Produces: Services `postgres:5432`, `redis:6379`; ConfigMap `wedding-ai-config`; Secret `wedding-ai-secrets`

- [ ] **Step 1: Add postgres + redis Deployments/Services**

Use `postgres:17-alpine` and `redis:7-alpine` matching compose. Postgres env: `POSTGRES_DB=wedding_ai_development`, `POSTGRES_USER=postgres`, `POSTGRES_PASSWORD` from secret key `postgres-password`.

- [ ] **Step 2: ConfigMap**

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: wedding-ai-config
data:
  AI_SERVICE_URL: "http://ai-service:8000"
  REDIS_URL: "redis://redis:6379/0"
  DB_HOST: "postgres"
  DB_PORT: "5432"
  DB_USERNAME: "postgres"
  DB_NAME: "wedding_ai_development"
  RAILS_ENV: "development"
  FRONTEND_ORIGINS: "http://wedding.127.0.0.1.nip.io"
  ACTION_CABLE_URL: "ws://wedding.127.0.0.1.nip.io/cable"
```

- [ ] **Step 3: Secret example**

Keys: `postgres-password`, `OPENAI_API_KEY`, `JWT_SECRET`, `AI_INTERNAL_TOKEN`, `DB_PASSWORD`.

- [ ] **Step 4: Update kustomization resources list** to include postgres, redis, configmap, and secret (document that engineers copy `secret.yaml.example` → `secret.yaml` before apply).

- [ ] **Step 5: Commit**

```bash
git add deploy/k3d/base/ .gitignore
git commit -m "chore: add k3d postgres, redis, config, and secret templates"
```

---

### Task 3: Application Deployments, Services, and Ingress

**Files:**
- Create: `deploy/k3d/base/ai-service.yaml`
- Create: `deploy/k3d/base/backend.yaml`
- Create: `deploy/k3d/base/backend-worker.yaml`
- Create: `deploy/k3d/base/frontend.yaml`
- Create: `deploy/k3d/base/ingress.yaml`
- Create: `deploy/k3d/base/prometheus.yaml` (optional scrape ConfigMap reuse)
- Modify: `scripts/k3d-up.sh` (build + `k3d image import`)
- Modify: `frontend/docker/nginx.conf` (add `/cable` proxy)
- Modify: `README.md`

**Interfaces:**
- Ingress host: `wedding.127.0.0.1.nip.io`
- Paths: `/` → frontend:80; `/api` → backend:3000; `/cable` → backend:3000
- Backend worker command: `bundle exec sidekiq` (Sidekiq gem added in Task 4; for Phase 0 worker can no-op until gem exists—**add Sidekiq gem in Task 4 before requiring worker in CI smoke**, or ship worker Deployment in Task 4)

**Ordering note:** Create Ingress + app Deployments here using images `wedding-ai-backend:local`, `wedding-ai-ai-service:local`, `wedding-ai-frontend:local`. Defer `backend-worker` Deployment until Task 4 adds Sidekiq (include placeholder commented or create in Task 4).

- [ ] **Step 1: Update nginx for Cable**

```nginx
  location /cable {
    proxy_pass ${VITE_API_PROXY_TARGET};
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_read_timeout 86400;
  }
```

In k3d frontend image, set `VITE_API_PROXY_TARGET=http://backend:3000`.

- [ ] **Step 2: Write Ingress**

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: wedding-ai
  annotations:
    traefik.ingress.kubernetes.io/router.entrypoints: web
spec:
  rules:
    - host: wedding.127.0.0.1.nip.io
      http:
        paths:
          - path: /api
            pathType: Prefix
            backend:
              service:
                name: backend
                port:
                  number: 3000
          - path: /cable
            pathType: Prefix
            backend:
              service:
                name: backend
                port:
                  number: 3000
          - path: /
            pathType: Prefix
            backend:
              service:
                name: frontend
                port:
                  number: 80
```

- [ ] **Step 3: Extend `k3d-up.sh` to build and import**

```bash
docker build -t wedding-ai-backend:local "${ROOT}/backend"
docker build -t wedding-ai-ai-service:local "${ROOT}/ai_service"
docker build -t wedding-ai-frontend:local "${ROOT}/frontend"
k3d image import wedding-ai-backend:local wedding-ai-ai-service:local wedding-ai-frontend:local -c "$CLUSTER"
kubectl apply -k "${ROOT}/deploy/k3d/base"
kubectl -n wedding-ai rollout status deploy/backend --timeout=180s
echo "Open http://wedding.127.0.0.1.nip.io/"
```

- [ ] **Step 4: Smoke test**

Run: `./scripts/k3d-up.sh` then  
`curl -sS -o /dev/null -w "%{http_code}" http://wedding.127.0.0.1.nip.io/up`  
Expected: `200`  
`curl -sS -o /dev/null -w "%{http_code}" http://wedding.127.0.0.1.nip.io/`  
Expected: `200`

- [ ] **Step 5: Document in README** that k3d + nip.io is the primary path; compose is fallback.

- [ ] **Step 6: Commit**

```bash
git add deploy/k3d/base/ frontend/docker/nginx.conf scripts/k3d-up.sh README.md docs/README.md
git commit -m "feat: deploy Wedding-AI to k3d on wedding.127.0.0.1.nip.io"
```

---

### Task 4: Sidekiq + JWT gems and Cable Redis adapter

**Files:**
- Modify: `backend/Gemfile`
- Create: `backend/config/sidekiq.yml`
- Create: `backend/config/cable.yml`
- Create: `backend/config/initializers/sidekiq.rb`
- Modify: `backend/config/environments/development.rb` (cable allowed request origins include nip.io)
- Modify: `backend/config/routes.rb` (mount cable)
- Create: `deploy/k3d/base/backend-worker.yaml`
- Modify: `backend/Dockerfile` if needed for worker CMD clarity (worker uses same image)

**Interfaces:**
- Produces: Sidekiq process; ActionCable Redis adapter; `JWT_SECRET` / `AI_INTERNAL_TOKEN` env

- [ ] **Step 1: Add gems**

```ruby
gem "sidekiq"
gem "jwt"
```

Run: `cd backend && bundle install`

- [ ] **Step 2: cable.yml**

```yaml
development: &redis
  adapter: redis
  url: <%= ENV.fetch("REDIS_URL", "redis://localhost:6379/0") %>

test:
  adapter: test

production:
  <<: *redis
```

- [ ] **Step 3: sidekiq.yml + initializer**

```yaml
# config/sidekiq.yml
:concurrency: 5
:queues:
  - default
  - ai_ask
```

```ruby
# config/initializers/sidekiq.rb
Sidekiq.configure_server do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }
end
Sidekiq.configure_client do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }
end
```

- [ ] **Step 4: Mount ActionCable in routes**

```ruby
mount ActionCable.server => "/cable"
```

- [ ] **Step 5: backend-worker Deployment**

Same image as backend; command:

```yaml
command: ["bundle", "exec", "sidekiq", "-C", "config/sidekiq.yml"]
```

Env from ConfigMap + Secret (same as backend).

- [ ] **Step 6: Commit**

```bash
git add backend/Gemfile backend/Gemfile.lock backend/config/ deploy/k3d/base/backend-worker.yaml
git commit -m "feat: add Sidekiq worker and Redis ActionCable adapter"
```

---

### Task 5: JWT authenticator and Authenticatable concern

**Files:**
- Create: `backend/app/services/jwt_authenticator.rb`
- Create: `backend/app/controllers/concerns/authenticatable.rb`
- Create: `backend/spec/services/jwt_authenticator_spec.rb`
- Create: `backend/spec/support/auth_helpers.rb`
- Modify: `backend/spec/rails_helper.rb` (require support)

**Interfaces:**
- Consumes: `ENV["JWT_SECRET"]`, `Authorization: Bearer <token>`
- Produces:
  - `JwtAuthenticator.decode!(token) -> { user_id:, wedding_ids: Array<Integer>, roles: Array<String> }`
  - `Authenticatable#authenticate_jwt!`, `#current_auth`, `#assert_wedding_access!(wedding_id)`

JWT payload claims (HS256):

```json
{
  "sub": "user-1",
  "wedding_ids": [1],
  "roles": ["member"],
  "exp": 1893456000
}
```

- [ ] **Step 1: Write failing specs**

```ruby
# spec/services/jwt_authenticator_spec.rb
RSpec.describe JwtAuthenticator do
  let(:secret) { "test-secret" }

  before { stub_const("ENV", ENV.to_hash.merge("JWT_SECRET" => secret)) }

  it "decodes a valid token" do
    token = JWT.encode({ "sub" => "u1", "wedding_ids" => [1], "roles" => ["member"], "exp" => 1.day.from_now.to_i }, secret, "HS256")
    payload = described_class.decode!(token)
    expect(payload[:user_id]).to eq("u1")
    expect(payload[:wedding_ids]).to eq([1])
  end

  it "raises on invalid token" do
    expect { described_class.decode!("nope") }.to raise_error(JwtAuthenticator::InvalidToken)
  end
end
```

- [ ] **Step 2: Run to verify fail**

Run: `cd backend && bundle exec rspec spec/services/jwt_authenticator_spec.rb`  
Expected: FAIL (uninitialized constant JwtAuthenticator)

- [ ] **Step 3: Implement**

```ruby
# frozen_string_literal: true
class JwtAuthenticator
  class InvalidToken < StandardError; end

  def self.decode!(token)
    secret = ENV.fetch("JWT_SECRET")
    payload, = JWT.decode(token, secret, true, algorithm: "HS256")
    {
      user_id: payload.fetch("sub"),
      wedding_ids: Array(payload["wedding_ids"]).map(&:to_i),
      roles: Array(payload["roles"]).map(&:to_s),
    }
  rescue KeyError, JWT::DecodeError => e
    raise InvalidToken, e.message
  end
end
```

```ruby
# app/controllers/concerns/authenticatable.rb
module Authenticatable
  extend ActiveSupport::Concern

  def authenticate_jwt!
    header = request.headers["Authorization"].to_s
    token = header.delete_prefix("Bearer ").strip
    raise JwtAuthenticator::InvalidToken, "missing" if token.blank?
    @current_auth = JwtAuthenticator.decode!(token)
  rescue JwtAuthenticator::InvalidToken
    render json: { error: "unauthorized" }, status: :unauthorized
  end

  def current_auth
    @current_auth
  end

  def assert_wedding_access!(wedding_id)
    id = wedding_id.to_i
    return if current_auth[:wedding_ids].include?(id)
    render json: { error: "forbidden" }, status: :forbidden
  end
end
```

- [ ] **Step 4: Run specs — expect PASS**

- [ ] **Step 5: Auth helper for request specs**

```ruby
module AuthHelpers
  def auth_headers(wedding_ids:, user_id: "user-1", secret: ENV.fetch("JWT_SECRET", "test-secret"))
    token = JWT.encode(
      { "sub" => user_id, "wedding_ids" => wedding_ids, "roles" => ["member"], "exp" => 1.day.from_now.to_i },
      secret,
      "HS256"
    )
    { "Authorization" => "Bearer #{token}" }
  end
end
```

Set `JWT_SECRET=test-secret` in `rails_helper` / test env.

- [ ] **Step 6: Commit**

```bash
git add backend/app/services/jwt_authenticator.rb backend/app/controllers/concerns/authenticatable.rb backend/spec/
git commit -m "feat: add JWT authenticator and wedding membership helpers"
```

---

### Task 6: AiAskRun model and migration

**Files:**
- Create: `backend/db/migrate/XXXXXXXX_create_ai_ask_runs.rb`
- Create: `backend/app/models/ai_ask_run.rb`
- Modify: `backend/app/models/wedding.rb` (`has_many :ai_ask_runs`)
- Create: `backend/spec/models/ai_ask_run_spec.rb`
- Create: `backend/spec/factories/ai_ask_runs.rb`

**Interfaces:**
- Produces: `AiAskRun` with statuses `%w[pending queued running completed failed]`, fields: `wedding_id`, `user_id`, `question`, `status`, `answer`, `error_message`, `heartbeat_at`

- [ ] **Step 1: Failing model spec** for validations and status enum/inclusion

- [ ] **Step 2: Migration**

```ruby
create_table :ai_ask_runs do |t|
  t.references :wedding, null: false, foreign_key: true
  t.string :user_id, null: false
  t.text :question, null: false
  t.string :status, null: false, default: "pending"
  t.text :answer
  t.text :error_message
  t.datetime :heartbeat_at
  t.timestamps
end
add_index :ai_ask_runs, [:wedding_id, :created_at]
```

- [ ] **Step 3: Model**

```ruby
class AiAskRun < ApplicationRecord
  STATUSES = %w[pending queued running completed failed].freeze
  belongs_to :wedding
  validates :user_id, :question, :status, presence: true
  validates :status, inclusion: { in: STATUSES }
end
```

- [ ] **Step 4: Migrate + specs PASS**

- [ ] **Step 5: Commit**

```bash
git commit -am "feat: add AiAskRun model for async ask jobs"
```

---

### Task 7: AskJobsController create/show

**Files:**
- Create: `backend/app/controllers/api/ask_jobs_controller.rb`
- Modify: `backend/config/routes.rb`
- Create: `backend/spec/requests/ask_jobs_spec.rb`
- Create: `backend/app/jobs/ai_ask_run_job.rb` (enqueue stub that no-ops until Task 8)

**Interfaces:**
- `POST /api/weddings/:wedding_id/ask_jobs` → 202 `{ run_id:, status: }`
- `GET /api/weddings/:wedding_id/ask_jobs/:id` → 200 run snapshot
- Requires JWT; membership 403; blank question 422

- [ ] **Step 1: Write request specs**

```ruby
RSpec.describe "Api::AskJobs", type: :request do
  let(:wedding) { create(:wedding) }
  let(:headers) { auth_headers(wedding_ids: [wedding.id]) }

  it "creates a run and returns 202" do
    expect {
      post "/api/weddings/#{wedding.id}/ask_jobs",
           params: { question: "How many guests?" },
           headers: headers,
           as: :json
    }.to change(AiAskRun, :count).by(1)
    expect(response).to have_http_status(:accepted)
    expect(response.parsed_body).to include("run_id", "status")
  end

  it "returns 401 without JWT" do
    post "/api/weddings/#{wedding.id}/ask_jobs", params: { question: "x" }, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it "returns 403 for wedding not in token" do
    post "/api/weddings/#{wedding.id}/ask_jobs",
         params: { question: "x" },
         headers: auth_headers(wedding_ids: [0]),
         as: :json
    expect(response).to have_http_status(:forbidden)
  end
end
```

- [ ] **Step 2: Run — expect FAIL**

- [ ] **Step 3: Implement controller + routes**

```ruby
# routes
post "/weddings/:wedding_id/ask_jobs", to: "ask_jobs#create"
get "/weddings/:wedding_id/ask_jobs/:id", to: "ask_jobs#show"
```

```ruby
module Api
  class AskJobsController < ApplicationController
    include Authenticatable
    before_action :authenticate_jwt!
    before_action :set_wedding
    before_action -> { assert_wedding_access!(@wedding.id) }

    def create
      question = params.require(:question).to_s.strip
      return render(json: { error: "question required" }, status: :unprocessable_entity) if question.blank?

      run = @wedding.ai_ask_runs.create!(
        user_id: current_auth[:user_id],
        question: question,
        status: "queued"
      )
      AiAskRunJob.perform_later(run.id)
      render json: { run_id: run.id, status: run.status }, status: :accepted
    end

    def show
      run = @wedding.ai_ask_runs.find(params[:id])
      render json: {
        run_id: run.id,
        status: run.status,
        answer: run.answer,
        error: run.error_message,
        updated_at: run.updated_at,
      }
    end

    private

    def set_wedding
      @wedding = Wedding.find(params[:wedding_id])
    end
  end
end
```

```ruby
class AiAskRunJob < ApplicationJob
  queue_as :ai_ask
  def perform(run_id)
    # Implemented in Task 8
  end
end
```

Use `config.active_job.queue_adapter = :sidekiq` in development/production.

- [ ] **Step 4: Specs PASS**

- [ ] **Step 5: Commit**

```bash
git commit -am "feat: add authenticated ask_jobs create and show endpoints"
```

---

### Task 8: Sidekiq job calls AI `POST /runs` + Python `/runs` stub

**Files:**
- Modify: `backend/app/jobs/ai_ask_run_job.rb`
- Modify: `backend/app/services/ai_agent_client.rb` (`start_run`)
- Create: `backend/spec/jobs/ai_ask_run_job_spec.rb`
- Modify: `ai_service/app/main.py`
- Create: `ai_service/app/services/runs.py`
- Create: `ai_service/app/progress.py`
- Create: `ai_service/tests/test_runs.py` (or pytest path used by project)

**Interfaces:**
- Rails → `POST {AI_SERVICE_URL}/runs` with JSON:

```json
{
  "run_id": 123,
  "wedding_id": 1,
  "question": "...",
  "auth_context": { "user_id": "u1", "roles": ["member"] }
}
```

Header: `X-Internal-Token: $AI_INTERNAL_TOKEN`

- Python publishes Redis channel `ai_ask_run:<run_id>` messages:

```json
{ "type": "run.started", "run_id": 123 }
{ "type": "step.started", "run_id": 123, "step": "synthesize" }
{ "type": "run.completed", "run_id": 123, "answer": "..." }
{ "type": "run.failed", "run_id": 123, "error": "..." }
```

- Python uses existing ask pipeline (load context via Rails internal tool later; **for Phase 2**, Rails job preloads context with `AskContextBuilder` and sends it in `/runs` body as `context` — keeps Python DB-free).

**Concrete `/runs` request (Phase 2):**

```json
{
  "run_id": 123,
  "wedding_id": 1,
  "question": "...",
  "auth_context": { "user_id": "u1", "roles": ["member"] },
  "wedding": {},
  "guests": [],
  "tasks": [],
  "guestbook_entries": []
}
```

- [ ] **Step 1: Pytest for `/runs` happy path** (httpx AsyncClient, mock OpenAI/generate_answer)

- [ ] **Step 2: Implement `progress.py`**

```python
import json
import os
import redis

CHANNEL_PREFIX = "ai_ask_run:"

def publish(run_id: int, event: dict) -> None:
    r = redis.from_url(os.environ.get("REDIS_URL", "redis://localhost:6379/0"))
    payload = {**event, "run_id": run_id}
    r.publish(f"{CHANNEL_PREFIX}{run_id}", json.dumps(payload))
```

- [ ] **Step 3: Implement `runs.py`** — set status callbacks: publish started → reuse summarize+RAG+answer from `main.py` helpers → publish completed/failed. Do **not** add LangGraph yet.

- [ ] **Step 4: Wire `POST /runs`** with internal token check:

```python
def require_internal_token(authorization_header: str | None, x_internal: str | None) -> None:
    expected = os.environ["AI_INTERNAL_TOKEN"]
    token = x_internal or ""
    if token != expected:
        raise HTTPException(status_code=401, detail="unauthorized")
```

- [ ] **Step 5: AiAgentClient#start_run + AiAskRunJob**

Job flow:
1. Load run; mark `running`; touch `heartbeat_at`
2. Build context via `AskContextBuilder`
3. Call `start_run(...)`
4. On success: `update!(status: "completed", answer: ...)`
5. On error: `update!(status: "failed", error_message: ...)`

Note: Progress events during the run come from Python Redis; final DB answer still updated by job from HTTP response **or** from a Python callback. **Choose HTTP response body `{ answer }`** for finalize in this plan so Rails remains source of truth for `AiAskRun.answer`.

- [ ] **Step 6: Tests PASS (RSpec job + pytest)**

- [ ] **Step 7: Commit**

```bash
git commit -am "feat: Sidekiq ask runs call AI /runs with Redis progress events"
```

---

### Task 9: Redis → ActionCable progress relay + AiAskRunChannel

**Files:**
- Create: `backend/app/channels/ai_ask_run_channel.rb`
- Create: `backend/app/channels/application_cable/connection.rb`
- Create: `backend/app/channels/application_cable/channel.rb`
- Create: `backend/app/services/ai_run_progress_relay.rb`
- Create: `backend/bin/ai_ask_progress_relay` (or Sidekiq forever job / thread in Puma initializer)
- Create: `backend/spec/channels/ai_ask_run_channel_spec.rb`
- Modify: `deploy/k3d/base/backend.yaml` if relay runs as separate command — prefer **`backend-relay` Deployment** same image: `rails runner 'AiRunProgressRelay.new.start!'` OR Sidekiq subscriber on boot.

**Interfaces:**
- Connection identifies user via JWT query param `token` or `Authorization` (ActionCable: `params[:token]`)
- Channel stream: `ai_ask_run_<id>`
- Reject subscribe if run’s wedding not in JWT `wedding_ids`

**Recommended relay process:** Deployment `backend-relay` with:

```bash
bundle exec rails runner "AiRunProgressRelay.new.blocking_listen!"
```

```ruby
class AiRunProgressRelay
  def blocking_listen!
    redis = Redis.new(url: ENV.fetch("REDIS_URL"))
    redis.psubscribe("ai_ask_run:*") do |on|
      on.pmessage do |_pattern, _channel, message|
        event = JSON.parse(message)
        run_id = event.fetch("run_id")
        ActionCable.server.broadcast("ai_ask_run_#{run_id}", event)
      end
    end
  end
end
```

- [ ] **Step 1: Channel specs** — rejected without token; accepted with membership; broadcast received

- [ ] **Step 2: Implement Connection + Channel**

```ruby
module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_auth

    def connect
      token = request.params[:token].presence
      reject_unauthorized_connection if token.blank?
      self.current_auth = JwtAuthenticator.decode!(token)
    rescue JwtAuthenticator::InvalidToken
      reject_unauthorized_connection
    end
  end
end

class AiAskRunChannel < ApplicationCable::Channel
  def subscribed
    run = AiAskRun.find(params[:run_id])
    unless current_auth[:wedding_ids].include?(run.wedding_id)
      reject
      return
    end
    stream_from "ai_ask_run_#{run.id}"
  end
end
```

- [ ] **Step 3: Add `backend-relay` to kustomization + k3d-up**

- [ ] **Step 4: Tests PASS**

- [ ] **Step 5: Commit**

```bash
git commit -am "feat: relay AI run progress from Redis to ActionCable"
```

---

### Task 10: Frontend job + Cable primary path

**Files:**
- Modify: `frontend/src/hooks/useApi.js`
- Create: `frontend/src/hooks/useAskRunCable.js`
- Modify: `frontend/src/pages/AIQnAPage.jsx`
- Modify: `frontend/package.json` (add `@rails/actioncable` if used)
- Create: `frontend/src/lib/mintDevJwt.js` or document setting `localStorage.wedding_jwt` from a small `GET /api/dev/token` **dev-only** endpoint

**Dev JWT minting (required for k3d demo):**

- Create: `backend/app/controllers/api/dev_tokens_controller.rb` (only if `Rails.env.development?`)
- Route: `post /api/dev/token` with `{ wedding_id }` → returns JWT including that wedding — **development/test only**.

**Interfaces:**
- `createAskJob(weddingId, question) -> { run_id, status }`
- `getAskJob(weddingId, runId) -> snapshot`
- `useAskRunCable({ runId, token, onEvent })`

- [ ] **Step 1: Dev token endpoint + frontend stores JWT in `localStorage.wedding_jwt`**

- [ ] **Step 2: API helpers**

```js
async function createAskJob(weddingId, question) {
  const { data } = await client.post(`/api/weddings/${weddingId}/ask_jobs`, { question });
  return data;
}
```

- [ ] **Step 3: Cable hook** connects to `ws://wedding.127.0.0.1.nip.io/cable?token=...` (or relative `/cable?token=`), subscribes `AiAskRunChannel` with `{ run_id }`, handles `token.delta` / `run.completed` / `run.failed`, and polls `getAskJob` every 2s as backup.

- [ ] **Step 4: AIQnAPage** — try Cable path first; on failure fall back to existing `askWeddingAIStream` then `askWeddingAI`.

- [ ] **Step 5: Manual k3d verification**

1. Open `http://wedding.127.0.0.1.nip.io/`
2. Obtain dev JWT for a wedding
3. Ask a question; observe progressive status/answer without relying solely on SSE
4. Confirm sync SSE still works if Cable disconnected

- [ ] **Step 6: Commit**

```bash
git commit -am "feat: prefer ActionCable ask jobs in AI Q&A UI with SSE fallback"
```

---

### Task 11: Phase 0–2 verification checklist and docs

**Files:**
- Modify: `docs/README.md`
- Modify: `docs/ai-qa.md` (job + Cable flow)
- Modify: `docs/superpowers/specs/2026-11-29-async-agentic-architecture-design.md` (link to this plan under Document history)

- [ ] **Step 1: Run backend suite**

Run: `cd backend && bundle exec rspec`  
Expected: green

- [ ] **Step 2: Run AI tests**

Run: `cd ai_service && pytest` (or project’s usual command)  
Expected: green

- [ ] **Step 3: k3d smoke scripted checks**

```bash
curl -sS http://wedding.127.0.0.1.nip.io/up
# POST /api/dev/token, POST ask_jobs with Authorization, GET ask_jobs/:id
```

- [ ] **Step 4: Update docs** with Phase 0–2 behavior and pointer to follow-on phases 3–6.

- [ ] **Step 5: Commit**

```bash
git commit -am "docs: document k3d async ask job path for phases 0-2"
```

---

## Spec coverage (self-review)

| Spec item | Task(s) |
|-----------|---------|
| k3d + `wedding.127.0.0.1.nip.io` Ingress | 1–3 |
| ClusterIP AI only | 3 |
| JWT + membership 401/403 | 5, 7, 9 |
| `AiAskRun` + `ask_jobs` | 6–7 |
| Sidekiq → `/runs` | 4, 8 |
| Redis progress → ActionCable | 8–9 |
| Frontend primary Cable + SSE fallback | 10 |
| Keep sync `/ask` + SSE | 10 (untouched endpoints) |
| LangGraph / MCP / write tools | **Deferred** to follow-on plans (Phases 3–5) |
| Phase 6 default UX polish | **Deferred** |

## Placeholder scan

No TBD/TODO steps; Phase 3+ explicitly deferred to separate plans rather than left blank inside tasks.

## Type consistency

- Run id: integer `AiAskRun#id` / JSON `run_id`
- Redis channel: `ai_ask_run:<run_id>`
- Cable stream: `ai_ask_run_<run_id>`
- Auth payload keys: `user_id`, `wedding_ids`, `roles`
- Internal header: `X-Internal-Token`
