#!/usr/bin/env bash
# Checks the password policy through the app endpoint /api/admin/check-password.
# Fails (exit 1) if a weak password is accepted or a strong one rejected,
# and (exit 3) if the app does not enforce the variant's policy values.
set -euo pipefail

usage() {
  echo "usage: $0 <base-url> <cases-file>" >&2
  echo "  cases-file lines: 'weak|strong <password>  # comment'" >&2
  exit 2
}
[[ $# -eq 2 ]] || usage
base_url="$1"
cases="$2"
[[ -r "$cases" ]] || { echo "cannot read $cases" >&2; exit 2; }

here="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
. "$here/variant.env"
want_symbol=$([[ "$PASSWORD_REQUIRE_SYMBOL" == "yes" ]] && echo true || echo false)

policy="$(curl -fsS "$base_url/info" | jq -c '.password_policy')"
expected="{\"min_length\":$PASSWORD_MIN_LENGTH,\"require_symbol\":$want_symbol}"
if [[ "$policy" != "$expected" ]]; then
  echo "FAIL: app policy $policy != variant $expected" >&2
  exit 3
fi
echo "app policy matches the variant: $policy"

failed=0
while read -r expect password _; do
  [[ -z "${expect:-}" || "$expect" == \#* ]] && continue
  ok="$(jq -n --arg p "$password" '{password: $p}' |
    curl -fsS -X POST "$base_url/api/admin/check-password" -H 'content-type: application/json' -d @- | jq -r '.ok')"
  if [[ "$expect" == "weak" && "$ok" == "true" ]] || [[ "$expect" == "strong" && "$ok" != "true" ]]; then
    echo "FAIL: expected $expect, got ok=$ok for a ${#password}-char password" >&2
    failed=1
  else
    echo "ok:   $expect password (${#password} chars) -> ok=$ok"
  fi
done < "$cases"
exit "$failed"
