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
kubectl apply -k "${ROOT}/deploy/k3d/base"

echo "Cluster ready. After images/Ingress exist, open http://${HOST}/"