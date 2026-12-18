#!/usr/bin/env bash
# Simple HTTP load generator (bash + curl only) with an error count.
# Used for: HPA scale-up demo, and proving a rolling update / rollback loses no requests.
#   load.sh <url> [seconds=60] [concurrency=20]
# Prints status code counts; exit 1 if any request was not 2xx.
set -euo pipefail

usage() { echo "usage: $0 <url> [seconds] [concurrency]" >&2; exit 2; }
[[ $# -ge 1 ]] || usage
url="$1"
seconds="${2:-60}"
workers="${3:-20}"
out="$(mktemp)"
trap 'rm -f "$out"' EXIT
end=$((SECONDS + seconds))

worker() {
  while ((SECONDS < end)); do
    curl -s -o /dev/null -m 5 -w '%{http_code}\n' "$url" || echo 000
  done >> "$out"
}
echo "load: $url for ${seconds}s with $workers workers"
for _ in $(seq "$workers"); do worker & done
wait

total="$(wc -l < "$out")"
echo "requests: $total ($((total / seconds))/s)"
sort "$out" | uniq -c | awk '{printf "  HTTP %s: %s\n", $2, $1}'
bad="$(grep -cv '^2' "$out" || true)"
echo "non-2xx: $bad"
[[ "$bad" -eq 0 ]]
