#!/usr/bin/env bash
# Health check for the platform. Exit 0 = healthy, 1 = something is down.
#
#   healthcheck.sh <base-url>           HTTP checks: /healthz, /readyz, /info
#   healthcheck.sh <base-url> --k8s     + Kubernetes: nodes, app rollout, MySQL, ESO secrets
set -euo pipefail

usage() { echo "usage: $0 <base-url> [--k8s]" >&2; exit 2; }
[[ $# -ge 1 ]] || usage
url="${1%/}"
k8s="${2:-}"
failed=0
ok() { echo "OK    $*"; }
bad() { echo "FAIL  $*"; failed=1; }

check_http() { # check_http <path> <expected-code>
  local code
  code="$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$url$1" || echo 000)"
  if [[ "$code" == "$2" ]]; then ok "GET $1 -> $code"; else bad "GET $1 -> $code (want $2)"; fi
}

check_http /healthz 200
check_http /readyz 200
if info="$(curl -fsS -m 5 "$url/info" 2> /dev/null)"; then
  ok "version $(jq -r '.version + " (" + .git_sha[0:7] + ") on " + .hostname' <<< "$info")"
else
  bad "GET /info"
fi

if [[ "$k8s" == --k8s ]]; then
  notready="$(kubectl get nodes --no-headers | awk '$2 != "Ready"' | wc -l)"
  if [[ "$notready" -eq 0 ]]; then ok "all nodes Ready"; else bad "$notready node(s) not Ready"; fi
  if kubectl -n campus rollout status deployment/campus-app --timeout=10s > /dev/null 2>&1; then
    ok "deployment campus-app: $(kubectl -n campus get deploy campus-app -o jsonpath='{.status.readyReplicas}/{.spec.replicas}') ready"
  else
    bad "deployment campus-app not fully rolled out"
  fi
  if kubectl -n campus exec mysql-0 -c mysql -- mysqladmin ping --protocol=socket --silent > /dev/null 2>&1; then
    ok "mysql-0 answers"
  else
    bad "mysql-0 does not answer"
  fi
  for es in campus-app-secrets mysql-secrets; do
    status="$(kubectl -n campus get externalsecret "$es" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2> /dev/null || true)"
    if [[ "$status" == True ]]; then ok "externalsecret $es synced"; else bad "externalsecret $es not synced"; fi
  done
fi
exit "$failed"
