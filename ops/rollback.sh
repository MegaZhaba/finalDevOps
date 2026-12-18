#!/usr/bin/env bash
# Rollback in one command.
#   rollback.sh             previous revision (kubectl rollout undo)
#   rollback.sh <tag>       redeploy a known-good image tag (e.g. v1.1.0)
set -euo pipefail

usage() { echo "usage: $0 [image-tag]" >&2; exit 2; }
[[ "${1:-}" == -h ]] && usage
here="$(cd "$(dirname "$0")/.." && pwd)"
ns=campus

if [[ $# -eq 1 ]]; then
  exec "$here/ops/deploy.sh" "$1"
fi
echo "before: $(kubectl -n "$ns" get deploy campus-app -o jsonpath='{.spec.template.spec.containers[0].image}')"
kubectl -n "$ns" rollout undo deployment/campus-app
kubectl -n "$ns" rollout status deployment/campus-app --timeout=300s
echo "after:  $(kubectl -n "$ns" get deploy campus-app -o jsonpath='{.spec.template.spec.containers[0].image}')"
"$here/ops/healthcheck.sh" http://127.0.0.1 --k8s
