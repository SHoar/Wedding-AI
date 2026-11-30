# Wedding AI — common local commands
# Requires: https://github.com/casey/just (`brew install just`)
# Run `just` or `just --list` to see recipes.

set shell := ["bash", "-euo", "pipefail", "-c"]

root := justfile_directory()
cluster := env_var_or_default("K3D_CLUSTER_NAME", "wedding-ai")
host := "wedding.127.0.0.1.nip.io"
ns := "wedding-ai"

default:
    @just --list

# --- k3d (primary local stack) ---

# Create/start cluster, build+import images, apply manifests, wait for rollouts
k3d-up:
    {{root}}/scripts/k3d-up.sh

# Delete the wedding-ai k3d cluster
k3d-down:
    {{root}}/scripts/k3d-down.sh

# Stop cluster VMs without deleting (faster resume via k3d-start)
k3d-stop:
    k3d cluster stop {{cluster}}

# Start a previously stopped cluster
k3d-start:
    k3d cluster start {{cluster}}
    kubectl config use-context "k3d-{{cluster}}"

# Re-apply manifests only (no image rebuild)
k3d-apply:
    kubectl config use-context "k3d-{{cluster}}"
    kubectl apply -k {{root}}/deploy/k3d/base

# Rebuild images, import into k3d, restart app deployments
k3d-rebuild:
    #!/usr/bin/env bash
    set -euo pipefail
    ROOT="{{root}}"
    CLUSTER="{{cluster}}"
    kubectl config use-context "k3d-${CLUSTER}"
    docker build -t wedding-ai-backend:local "${ROOT}/backend"
    docker build -t wedding-ai-ai-service:local "${ROOT}/ai_service"
    docker build -t wedding-ai-frontend:local \
      --build-arg VITE_API_BASE_URL=/ \
      "${ROOT}/frontend"
    k3d image import \
      wedding-ai-backend:local \
      wedding-ai-ai-service:local \
      wedding-ai-frontend:local \
      -c "${CLUSTER}"
    kubectl -n {{ns}} rollout restart deploy/backend deploy/backend-worker deploy/backend-relay deploy/frontend deploy/ai-service
    kubectl -n {{ns}} rollout status deploy/backend --timeout=180s
    kubectl -n {{ns}} rollout status deploy/ai-service --timeout=180s
    echo "Rebuilt and restarted. Open http://{{host}}/"

# Pod status in the wedding-ai namespace
k3d-status:
    kubectl config use-context "k3d-{{cluster}}"
    kubectl -n {{ns}} get pods,svc,ingress

# Tail logs (usage: just k3d-logs ai-service)
k3d-logs deploy="ai-service":
    kubectl config use-context "k3d-{{cluster}}"
    kubectl -n {{ns}} logs -f "deploy/{{deploy}}"

# Copy secret example if missing
k3d-secrets:
    #!/usr/bin/env bash
    set -euo pipefail
    dest="{{root}}/deploy/k3d/base/secret.yaml"
    if [[ -f "$dest" ]]; then
      echo "Already exists: $dest"
    else
      cp "{{root}}/deploy/k3d/base/secret.yaml.example" "$dest"
      echo "Created $dest — set OPENAI_API_KEY and AI_INTERNAL_TOKEN"
    fi

# --- Ollama (OpenAI failover on the Mac host) ---

# Pull default failover models (chat + embeddings)
ollama-pull:
    ollama pull gemma3:4b
    ollama pull nomic-embed-text

# Show models currently loaded in Ollama
ollama-ps:
    curl -sS http://127.0.0.1:11434/api/ps | python3 -m json.tool

# --- Docker Compose (fallback stack) ---

compose-up:
    docker compose -f {{root}}/docker-compose.yml up --build

compose-down:
    docker compose -f {{root}}/docker-compose.yml down

compose-logs:
    docker compose -f {{root}}/docker-compose.yml logs -f

# --- Tests ---

test: test-ai test-backend test-frontend

test-ai:
    cd {{root}}/ai_service && (test -d .venv && . .venv/bin/activate; pytest -q)

test-backend:
    cd {{root}}/backend && bundle exec rspec

test-frontend:
    cd {{root}}/frontend && npm test

# --- Smoke ---

# Hit k3d health + mint a dev JWT (cluster must be up)
smoke:
    #!/usr/bin/env bash
    set -euo pipefail
    HOST="{{host}}"
    echo "GET http://${HOST}/up"
    curl -sfS --max-time 10 "http://${HOST}/up"
    echo
    echo "POST /api/dev/token"
    curl -sfS --max-time 10 -X POST "http://${HOST}/api/dev/token" \
      -H 'Content-Type: application/json' \
      -d '{"wedding_id":1}' | python3 -m json.tool
    echo "AI health (in-cluster):"
    kubectl -n {{ns}} exec deploy/ai-service -- python -c \
      'import urllib.request,json; print(json.load(urllib.request.urlopen("http://127.0.0.1:8000/health", timeout=10)))'
