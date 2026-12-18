#!/usr/bin/env bash
# Follows ONE request through the central logs (CloudWatch Logs Insights).
#   trace-request.sh <base-url> [request-id]
# Sends requests with a fixed X-Request-ID, waits for Fluent Bit to ship
# them, then queries every log line with that request_id (all pods).
set -euo pipefail

usage() { echo "usage: $0 <base-url> [request-id]" >&2; exit 2; }
[[ $# -ge 1 ]] || usage
url="${1%/}"
rid="${2:-trace-$(date +%s)}"
here="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
. "$here/variant.env"
group="/$RESOURCE_PREFIX/k8s/pods"

if [[ $# -lt 2 ]]; then
  echo "sending requests with X-Request-ID: $rid"
  curl -fsS -o /dev/null -H "X-Request-ID: $rid" -H 'content-type: application/json' \
    -X POST "$url/api/items" -d '{"title":"Servo MG996R","part_number":"SRV-MG996R","quantity":4}'
  curl -fsS -o /dev/null -H "X-Request-ID: $rid" "$url/api/items?limit=5"
  echo "waiting 30 s for Fluent Bit -> CloudWatch"
  sleep 30
fi

query="fields @timestamp, kubernetes.pod_name, kubernetes.host, method, path, status, duration_ms
| filter request_id = \"$rid\"
| sort @timestamp asc"
echo "Logs Insights query on $group:"
echo "$query"

qid="$(aws logs start-query --region "$AWS_REGION" --log-group-name "$group" \
  --start-time "$(($(date +%s) - 3600))" --end-time "$(date +%s)" \
  --query-string "$query" --query queryId --output text)"
for _ in $(seq 30); do
  result="$(aws logs get-query-results --region "$AWS_REGION" --query-id "$qid")"
  [[ "$(jq -r .status <<< "$result")" == Complete ]] && break
  sleep 2
done
jq -r '.results[] | map({(.field): .value}) | add
  | [."@timestamp", ."kubernetes.pod_name", .method, .path, .status, .duration_ms] | @tsv' <<< "$result" | column -t
[[ "$(jq '.results | length' <<< "$result")" -gt 0 ]] || { echo "no log lines found for $rid" >&2; exit 1; }
