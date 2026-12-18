#!/usr/bin/env bash
# Fills the SSM SecureString placeholders that Terraform created with strong
# random values. Only PLACEHOLDER values are replaced, so it is safe to re-run.
# Values never touch git, Terraform state, the terminal or CI logs.
# To change an existing password use ops/rotate-secret.sh instead.
set -euo pipefail

usage() { echo "usage: $0 [-p ssm-prefix] [-r region]   (defaults from variant.env)" >&2; exit 2; }
here="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
. "$here/variant.env"
prefix="/$RESOURCE_PREFIX"
region="$AWS_REGION"
while getopts "p:r:h" opt; do
  case "$opt" in
    p) prefix="$OPTARG" ;;
    r) region="$OPTARG" ;;
    *) usage ;;
  esac
done
command -v aws > /dev/null || { echo "aws cli not found" >&2; exit 1; }

# 20 random alphanumerics + "#Rb7": >= 14 chars, upper, lower, digit, symbol
# (meets the variant policy and MySQL validate_password; no quotes/backslashes).
gen_password() { printf '%s#Rb7' "$(head -c 64 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | cut -c1-20)"; }
gen_key() { head -c 96 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | cut -c1-48; }

declare -A secrets=(
  [app/secret-key]=key
  [mysql/root-password]=password
  [mysql/admin-password]=password
  [mysql/app-rw-password]=password
  [mysql/app-ro-password]=password
  [mysql/exporter-password]=password
  [grafana/admin-password]=password
)

for name in "${!secrets[@]}"; do
  param="$prefix/$name"
  current="$(aws ssm get-parameter --region "$region" --name "$param" --with-decryption \
    --query Parameter.Value --output text 2> /dev/null || echo MISSING)"
  if [[ "$current" == MISSING ]]; then
    echo "skip  $param (does not exist: run terraform apply first)" >&2
    continue
  fi
  if [[ "$current" != PLACEHOLDER* ]]; then
    echo "keep  $param (already set)"
    continue
  fi
  if [[ "${secrets[$name]}" == key ]]; then value="$(gen_key)"; else value="$(gen_password)"; fi
  aws ssm put-parameter --region "$region" --name "$param" --type SecureString --overwrite \
    --value "$value" > /dev/null
  echo "set   $param"
done
