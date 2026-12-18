#!/usr/bin/env bash
# One-time GitHub settings, as code (needs `gh auth login` with admin on the repo):
#   - main protected: PR required, all CI checks required and up to date, no force-push/deletion
#   - environments: staging (no gate), production (required reviewer = you)
#   - APP_URL variable for the environment links
#   github-setup.sh <owner/repo> <app-url>
# CHECKS overrides the required checks (a check that does not exist yet would block
# every PR), e.g. before the Terraform/monitoring PRs are merged:
#   CHECKS="lint-test gitleaks pip-audit iac-scan build-scan password-policy" github-setup.sh ...
set -euo pipefail

usage() { echo "usage: $0 <owner/repo> <app-url>" >&2; exit 2; }
[[ $# -eq 2 ]] || usage
repo="$1"
app_url="$2"
read -r -a checks <<< "${CHECKS:-lint-test gitleaks pip-audit iac-scan terraform manifests alert-rules build-scan password-policy}"

contexts="$(printf '%s\n' "${checks[@]}" | jq -R . | jq -s .)"
jq -n --argjson contexts "$contexts" '{
  required_status_checks: { strict: true, contexts: $contexts },
  enforce_admins: true,
  required_pull_request_reviews: { required_approving_review_count: 0, dismiss_stale_reviews: true },
  restrictions: null,
  allow_force_pushes: false,
  allow_deletions: false,
  required_linear_history: false,
  required_conversation_resolution: true
}' | gh api -X PUT "repos/$repo/branches/main/protection" --input - > /dev/null
echo "main protected; required checks: ${checks[*]}"

me="$(gh api user -q .id)"
gh api -X PUT "repos/$repo/environments/staging" > /dev/null
jq -n --argjson id "$me" '{reviewers: [{type: "User", id: $id}], deployment_branch_policy: null}' |
  gh api -X PUT "repos/$repo/environments/production" --input - > /dev/null
echo "environments: staging, production (required reviewer: you)"

gh variable set APP_URL --repo "$repo" --body "$app_url"
echo "variable APP_URL=$app_url"
