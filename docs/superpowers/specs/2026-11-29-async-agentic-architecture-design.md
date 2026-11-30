# Async / Agentic Architecture Design

**Date:** 2026-11-29  
**Status:** Approved  
**Scope:** Design approved; implementation proceeds via phased plans under `docs/superpowers/plans/`  
**Related:** [ARCH_REVIEW_AND_IMPROVE.md](../../../ARCH_REVIEW_AND_IMPROVE.md) (current sync ask + RAG review)

## Summary

Wedding-AI upgrades from a synchronous Rails→AI `/ask` path (with optional SSE) to a **hybrid async agentic system**:

- **Rails** owns job lifecycle, JWT/`wedding_id` authorization, ActionCable fan-out, and **all mutations** via tool adapters.
- **Python (LangGraph)** owns planner → parallel evidence gathering → synthesize, with durable graph checkpoints.
- **MCP** is a protocol façade over the same Rails tool adapters (full catalog specified; phased build).
- **k3d** is the primary delivery environment; public host is **`wedding.127.0.0.1.nip.io`**. Docker Compose remains image-build / emergency fallback only.

Temporal is explicitly out of scope.

## Current baseline (as-is)

| Area | Today |
|------|--------|
| Ask path | Sync `POST /api/weddings/:id/ask`; SSE `GET .../ask/stream` |
| AI stack | LangChain (summarize + RAG), PydanticAI (answer); no tools |
| Redis | Cache only (Rails + AI); not a job broker |
| Workers | None (no Sidekiq / ARQ) |
| Realtime | SSE proxy via `AskStreamController`; ActionCable unused |
| Auth | Frontend JWT stub only; Rails does not verify; no wedding membership |
| Deploy | Docker Compose; no Kubernetes manifests |

## Locked decisions

1. Full architecture design covering async jobs, parallel evidence, checkpoints, orchestration ownership, MCP tools, and auth at tool boundaries.
2. **Hybrid ownership** (Rails = lifecycle/auth/mutations; Python = LangGraph orchestration).
3. **Approach:** LangGraph checkpoints in Python + ActionCable progress.
4. **MCP:** Full tool surface in this spec; Phase 1 read-only, Phase 2 gated writes.
5. **Delivery:** k3d + `wedding.127.0.0.1.nip.io` (not Compose-only).

---

## 1. Ownership and topology

```text
React  --POST ask_jobs-->  Rails API  --Sidekiq-->  AI /runs (LangGraph)
  ^                         |  |                        |
  |                         |  +-- tool adapters <------+  (HTTP, wedding-bound)
  |                         |                            |
  +---- ActionCable <-------+---- Redis progress <-------+
        (/cable)                  (+ Sidekiq / cache)
```

### Rails owns

- JWT verification and wedding membership checks.
- `AiAskRun` persistence (status, answer, error, timestamps).
- Sidekiq enqueue of ask runs.
- ActionCable channel authorization and broadcast to clients.
- **All database mutations** through tool adapters.
- Internal service authentication toward AI/MCP callers.

### Python (ai-service) owns

- LangGraph graph execution: route → plan → gather → synthesize → optional act → finalize.
- RAG retrieval and context summarization (existing LangChain pieces).
- Graph checkpoints with `thread_id = run_id`.
- Publishing progress events to Redis for Rails to relay.

### Python must not

- Hold wedding database credentials or write wedding tables directly.
- Trust model-supplied `wedding_id` or user identity.
- Expose `/runs` or MCP on the public Ingress.

### MCP owns

- Protocol exposure of the **same** tool contracts as Rails adapters.
- No separate mutation path that bypasses Rails authz.

### Migration non-goals for v1 cutover

- Do not remove sync `POST /ask` or SSE `/ask/stream` until the job + Cable path is default and stable.
- Do not introduce Temporal.

---

## 2. Async job and ActionCable flow

### HTTP API

| Method | Path | Behavior |
|--------|------|----------|
| `POST` | `/api/weddings/:wedding_id/ask_jobs` | Verify JWT + membership; create `AiAskRun` (`pending`→`queued`); enqueue Sidekiq; return **202** `{ run_id }` |
| `GET` | `/api/weddings/:wedding_id/ask_jobs/:run_id` | Status snapshot for reconnect/fallback (`status`, `answer`, `error`, `updated_at`) |

Request body for create: `{ "question": "<string>" }` (non-blank).

### Sidekiq → AI

Worker payload includes at least:

- `run_id`
- `wedding_id` (server-bound, from membership check)
- `question`
- `auth_context` (opaque or HMAC-signed: `user_id`, roles, issued-at) for tool calls back into Rails

Worker calls AI `POST /runs` with that payload and an internal service credential.

### ActionCable

- Channel: `AiAskRunChannel`
- Subscribe params: `run_id`; reject unless the subscriber’s JWT membership covers the run’s `wedding_id`.
- Events (JSON):

| Event | Purpose |
|-------|---------|
| `run.started` | Graph began |
| `step.started` / `step.completed` | Node-level progress (`route`, `plan`, `gather`, …) |
| `token.delta` | Optional token streaming during synthesize |
| `tool.requested` / `tool.completed` | Tool lifecycle (Phase 2 writes may wait on client confirm) |
| `run.completed` | Final answer available |
| `run.failed` | Terminal failure with error code/message |

### Progress transport

1. LangGraph emits events keyed by `run_id` to Redis (pub/sub or stream).
2. Rails process (Cable-capable server and/or Sidekiq relay) reads events and `broadcast`s on `AiAskRunChannel`.
3. Cable authentication and wedding scoping stay in Rails — Python never talks to browsers.

### Failure and reconnect

- Client: resubscribe Cable + poll `GET ask_jobs/:run_id` if events were missed.
- Worker crash: LangGraph resumes from checkpoint (§3); Rails keeps `running` until heartbeat timeout, then `failed` or a single automatic retry.
- Heartbeat: AI or worker updates `AiAskRun.heartbeat_at` periodically while running.

### Fallback paths

- Keep `POST /ask` and `GET /ask/stream` during migration.
- Frontend prefers job + Cable once Phase 2 of delivery is live; falls back to SSE/sync on Cable failure.

---

## 3. LangGraph workflow, parallel evidence, checkpoints

### Graph nodes (bounded)

1. **`route`** — Classify: `docs_only` | `wedding_data` | `mixed` | `action`. Deterministic or small classifier; no writes.
2. **`plan`** — Emit a schema-validated list of typed sub-tasks (e.g. `fetch_guests`, `fetch_tasks`, `fetch_guestbook`, `rag_docs`). Planner does not execute tools itself.
3. **`gather`** — Fan-out independent evidence tools in parallel. Each call hits Rails read adapters and/or local RAG. Results stored as **evidence references** (ids, content hashes, Redis/object keys)—not full blobs in every checkpoint.
4. **`synthesize`** — Build the user-facing answer from evidence refs + RAG chunks (PydanticAI or graph LLM node).
5. **`act`** (Phase 2+) — Only when route is `action` and policy allows. Propose allowlisted write tools → Rails executes → results merge into state. Optional human confirmation via `tool.requested`.
6. **`finalize`** — Persist final answer on the run (via Rails callback/patch); emit `run.completed`.

### Checkpointing

- Checkpointer: LangGraph with `thread_id = run_id`.
- Primary store: Redis; optional Postgres mirror for durability across Redis flush.
- Checkpoint payload includes: request metadata, route, plan, step statuses, evidence refs, pending tool calls.
- Large artifacts (full guest lists, raw RAG chunk text) live outside the checkpoint and are re-fetched by ref when needed.
- On resume: skip completed `gather` branches; do not re-run finished LLM synthesize if finalize already has an answer.

### Bounded workflow rule

| Layer | Responsibility |
|-------|----------------|
| Deterministic software | Authz, DB reads/writes, approvals, idempotency keys |
| Model | Plan shape, evidence synthesis, tool *selection* |
| Never the model | Tenant identity, raw SQL, arbitrary HTTP |

---

## 4. MCP tool surface and security

### Auth context

1. Client sends `Authorization: Bearer <JWT>`.
2. Rails verifies JWT and confirms membership for `:wedding_id` in the URL.
3. That `wedding_id` is stamped on `AiAskRun` and passed to Python in **server-signed** run context.
4. Tool adapters **ignore** any `wedding_id` in model-supplied arguments; they always use the run’s bound wedding.

### Tool catalog

| Tool | Mode | Phase |
|------|------|-------|
| `get_wedding` | read | 1 |
| `list_guests` | read | 1 |
| `list_tasks` | read | 1 |
| `list_guestbook_entries` | read | 1 |
| `search_docs` | read (RAG) | 1 |
| `update_task` | write | 2 |
| `create_task` | write | 2 |
| `create_guestbook_entry` | write | 2 |
| `update_guest_rsvp` | write | 2 |

### Write-tool policy (Phase 2)

- Allowlist only; JSON-schema-validated arguments.
- Idempotency key per tool invocation.
- Optional confirmation: Cable `tool.requested` → client approve → graph resume.
- Audit log: actor, `wedding_id`, tool name, args hash, result status, `run_id`.

### MCP deployment

- `mcp-server` Deployment wraps Rails internal tool HTTP API.
- Phases 1–3: LangGraph calls Rails tool adapters over internal HTTP (same schemas as MCP).  
- Phase 4+: `mcp-server` exposes those adapters; LangGraph may call MCP or keep HTTP — contracts stay identical either way.
- AI service has no wedding DB credentials.
- No unbounded “call arbitrary URL” tool.

### Hard rules

- Model output never determines tenant identity.
- Cross-tenant tool args are rejected even if the model invents another wedding id.
- Rails↔AI (and Rails↔MCP) traffic uses a shared secret (or mTLS in a later hardening pass).
- Public Ingress does not expose `ai-service` or `mcp-server`.

---

## 5. k3d delivery on `wedding.127.0.0.1.nip.io`

### Cluster

- Local **k3d** cluster is the primary run and deploy target.
- Namespace: `wedding-ai`.
- Manifests: Kustomize under `deploy/k3d/` (base + overlays as needed).
- Bootstrap script: create cluster, build/import images, apply manifests, print the nip.io URL.
- Docker Compose: image build and emergency fallback only; product delivery assumes k3d.

### Workloads

| Workload | Role | Exposure |
|----------|------|----------|
| `frontend` | nginx SPA | Ingress `/` |
| `backend` | Rails API + ActionCable | Ingress `/api`, `/cable` |
| `backend-worker` | Sidekiq | ClusterIP |
| `ai-service` | FastAPI + LangGraph + RAG | ClusterIP |
| `mcp-server` | MCP façade | ClusterIP |
| `redis` | Cache, Sidekiq, Cable, checkpoints, progress | ClusterIP |
| `postgres` | App DB (+ optional checkpoint mirror) | ClusterIP |
| `prometheus` | Metrics scrape | ClusterIP (optional Ingress later) |

### Ingress

```text
Host: wedding.127.0.0.1.nip.io

  /        → frontend
  /api     → backend
  /cable   → backend (WebSocket; idle timeouts suitable for ActionCable)
```

- Use **k3d’s default Traefik** Ingress with WebSocket support on `/cable`.
- Local nip.io uses HTTP; TLS is out of scope for this design.
- Frontend API base remains same-origin (`/api`, `/cable`) so CORS stays simple.

### Config and secrets

- **Secrets:** `OPENAI_API_KEY`, database URL, `REDIS_URL`, JWT secret, Rails↔AI shared secret.
- **ConfigMaps:** `AI_SERVICE_URL=http://ai-service:8000`, MCP URL, non-secret feature flags.
- Images built from existing Dockerfiles; imported into k3d or pushed to a local registry.

### Observability

- Correlate `run_id` across Rails, Sidekiq, AI service, and Cable events.
- Metrics: run duration, step latency, tool error rate, checkpoint resume count, Cable disconnects.
- Retain AI `/metrics` scrape via in-cluster Prometheus.

---

## Phased delivery

| Phase | Deliverable |
|-------|-------------|
| **0** | k3d bootstrap + base Deployments/Services/Ingress on `wedding.127.0.0.1.nip.io` (parity with today’s compose app) |
| **1** | JWT verify + wedding membership; `AiAskRun`; `POST/GET ask_jobs` |
| **2** | ActionCable progress; Python `POST /runs`; Redis progress relay; frontend primary path |
| **3** | LangGraph route/plan/gather/synthesize + checkpoints + resume |
| **4** | MCP + Rails read tool adapters (`get_wedding`, lists, `search_docs`) |
| **5** | MCP write tools: gated mutations, idempotency, optional confirm, audit |
| **6** | Job + Cable as default UX; keep sync/SSE as documented fallback |

Each phase ships and is testable on k3d before the next begins.

---

## Testing strategy

| Layer | Coverage |
|-------|----------|
| Tool adapters | Schema validation; wedding binding rejects cross-tenant args |
| LangGraph | Plan schema; parallel gather; checkpoint resume skips completed nodes |
| Rails request specs | `ask_jobs` authz; unauthorized wedding → 403/404 |
| Cable | Subscription rejected without membership; event shape |
| Frontend | Subscribe → progress → completed; reconnect via `GET ask_jobs/:id` |
| k3d smoke | Ingress `/`, `/api/up` (or `/up`), Cable upgrade path |

---

## Error handling

| Condition | Behavior |
|-----------|----------|
| Invalid/missing JWT | 401 on `ask_jobs` and Cable subscribe |
| Wedding not in membership | 403 Forbidden |
| AI unreachable | Run → `failed`; Cable `run.failed`; circuit/breaker patterns retained for sync fallback |
| Tool failure | Step fails; retry policy per tool (reads: retry once; writes: no blind retry without idempotency key) |
| Checkpoint corrupt | Fail run; do not silently invent state |
| Ingress WebSocket failure | Client falls back to polling `GET ask_jobs/:id`, then SSE/sync if configured |

---

## Out of scope

- Temporal (or other external workflow engines).
- Python direct access to Postgres wedding tables.
- Replacing RAG quality work already covered in `ARCH_REVIEW_AND_IMPROVE.md` (chunking, hybrid search, etc.) — orthogonal and may proceed in parallel.
- Production multi-region / cloud Ingress (this spec targets local k3d + nip.io).

---

## Success criteria

1. Spec is complete enough to drive a phased implementation plan without reopening ownership or delivery host decisions.
2. Tenant identity is defined as server-bound for every run and tool call.
3. k3d + `wedding.127.0.0.1.nip.io` is the documented default developer path for the new architecture.
4. MCP catalog and phase split (read vs write) are explicit.

---

## Document history

| Date | Change |
|------|--------|
| 2026-11-29 | Initial design from brainstorming (Hybrid + LangGraph/ActionCable + full MCP + k3d/nip.io) |
| 2026-11-29 | Approved; implementation plan for Phases 0–2: [../plans/2026-11-29-k3d-async-agentic-phase-0-2.md](../plans/2026-11-29-k3d-async-agentic-phase-0-2.md) |
