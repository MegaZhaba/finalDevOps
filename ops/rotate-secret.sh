#!/usr/bin/env bash
# Rotates one secret end to end, without downtime:
#   secret manager (SSM) -> External Secrets -> Kubernetes Secret -> app
#
#   rotate-secret.sh app_rw       MySQL user password (dual-password: old one keeps
#   rotate-secret.sh app_ro       working until the new one is live, then is discarded)
#   rotate-secret.sh exporter
#   rotate-secret.sh secret-key   the app's SECRET_KEY
set -euo pipefail

usage() { echo "usage: $0 app_rw|app_ro|exporter|secret-key" >&2; exit 2; }
[[ $# -eq 1 ]] || usage
target="$1"
here="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
. "$here/variant.env"
prefix="/$RESOURCE_PREFIX"
ns=campus

case "$target" in
  app_rw) param="mysql/app-rw-password" ;;
  app_ro) param="mysql/app-ro-password" ;;
  exporter) param="mysql/exporter-password" ;;
  secret-key) param="app/secret-key" ;;
  *) usage ;;
esac

gen_password() { printf '%s#Rb7' "$(head -c 64 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | cut -c1-20)"; }
gen_key() { head -c 96 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | cut -c1-48; }
root_sql() { # run SQL as root inside the MySQL pod (root only works from localhost)
  kubectl -n "$ns" exec -i mysql-0 -c mysql -- bash -c \
    'MYSQL_PWD="$(cat /run/secrets/mysql/root-password)" mysql --protocol=socket -uroot'
}
secret_hash() { kubectl -n "$ns" get secret "$1" -o json | jq -r '.data | tostring' | sha256sum | cut -c1-12; }

before_app="$(secret_hash campus-app-secrets)"
before_db="$(secret_hash mysql-secrets)"

if [[ "$target" == secret-key ]]; then
  new="$(gen_key)"
else
  new="$(gen_password)"
  echo "1/5 MySQL: new password for $target, old one retained (dual password)"
  printf "ALTER USER '%s'@'%%' IDENTIFIED BY '%s' RETAIN CURRENT PASSWORD;\n" "$target" "$new" | root_sql
fi

echo "2/5 SSM: put $prefix/$param"
aws ssm put-parameter --region "$AWS_REGION" --name "$prefix/$param" --type SecureString --overwrite --value "$new" > /dev/null
unset new

echo "3/5 External Secrets: force a sync"
kubectl -n "$ns" annotate externalsecret campus-app-secrets mysql-secrets force-sync="$(date +%s)" --overwrite > /dev/null
for _ in $(seq 30); do
  [[ "$(secret_hash campus-app-secrets)" != "$before_app" || "$(secret_hash mysql-secrets)" != "$before_db" ]] && break
  sleep 2
done
echo "    campus-app-secrets $before_app -> $(secret_hash campus-app-secrets)"
echo "    mysql-secrets      $before_db -> $(secret_hash mysql-secrets)"

echo "4/5 roll the consumers"
case "$target" in
  app_rw | secret-key) kubectl -n "$ns" rollout restart deployment/campus-app
    kubectl -n "$ns" rollout status deployment/campus-app --timeout=180s ;;
  exporter) kubectl -n "$ns" rollout restart statefulset/mysql
    kubectl -n "$ns" rollout status statefulset/mysql --timeout=300s ;;
  app_ro) kubectl -n monitoring rollout restart deployment -l app.kubernetes.io/name=grafana || true ;;
esac

if [[ "$target" != secret-key ]]; then
  echo "5/5 MySQL: discard the old password"
  printf "ALTER USER '%s'@'%%' DISCARD OLD PASSWORD;\n" "$target" | root_sql
fi
echo "done: $target rotated. Check: ops/healthcheck.sh --k8s"
