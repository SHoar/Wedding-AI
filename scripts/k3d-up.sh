#!/usr/bin/env bash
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

if command -v docker >/dev/null; then
  echo "Building local images..."
  docker build -t wedding-ai-backend:local "${ROOT}/backend"
  docker build -t wedding-ai-ai-service:local "${ROOT}/ai_service"
  docker build -t wedding-ai-frontend:local \
    --build-arg VITE_API_BASE_URL=/ \
    "${ROOT}/frontend"
  echo "Importing images into k3d cluster ${CLUSTER}..."
  k3d image import \
    wedding-ai-backend:local \
    wedding-ai-ai-service:local \
    wedding-ai-frontend:local \
    -c "$CLUSTER"
else
  echo "docker not found; skipping image build/import (apply manifests only)" >&2
fi

kubectl apply -k "${ROOT}/deploy/k3d/base"

if kubectl -n wedding-ai get deploy/backend >/dev/null 2>&1; then
  kubectl -n wedding-ai rollout status deploy/backend --timeout=180s
  kubectl -n wedding-ai rollout status deploy/backend-worker --timeout=180s
  kubectl -n wedding-ai rollout status deploy/backend-relay --timeout=180s
  kubectl -n wedding-ai rollout status deploy/frontend --timeout=180s
  kubectl -n wedding-ai rollout status deploy/ai-service --timeout=180s
fi

echo "Open http://${HOST}/"