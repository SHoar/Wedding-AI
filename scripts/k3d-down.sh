#!/usr/bin/env bash
set -euo pipefail
CLUSTER="${K3D_CLUSTER_NAME:-wedding-ai}"

if ! command -v k3d >/dev/null; then
  echo "k3d is required" >&2
  exit 1
fi

if ! k3d cluster list 2>/dev/null | grep -q "^${CLUSTER} "; then
  echo "Cluster ${CLUSTER} is not running (nothing to delete)."
  exit 0
fi

echo "Deleting k3d cluster ${CLUSTER}..."
k3d cluster delete "$CLUSTER"
echo "Deleted ${CLUSTER}."
