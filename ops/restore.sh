#!/usr/bin/env bash
# Restores MySQL from a backup in S3 into the running StatefulSet.
#
#   restore.sh latest            newest object under s3://<bucket>/mysql/
#   restore.sh <s3-key>          e.g. mysql/campus-20261218T015700Z.sql.gz
#
# Runs where kubectl and the aws cli work (the k3s server / CI runner).
# Restores as the admin user (DDL on campus.*), then prints the row count.
set -euo pipefail

usage() { echo "usage: $0 latest|<s3-key> [-y]   (-y: do not ask for confirmation)" >&2; exit 2; }
[[ $# -ge 1 ]] || usage
which="$1"
yes="${2:-}"
here="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
. "$here/variant.env"
bucket="${BACKUP_BUCKET:-$RESOURCE_PREFIX-backups}"
ns=campus

if [[ "$which" == latest ]]; then
  key="$(aws s3api list-objects-v2 --bucket "$bucket" --prefix mysql/ \
    --query 'sort_by(Contents, &LastModified)[-1].Key' --output text)"
  [[ "$key" != None && -n "$key" ]] || { echo "no backups in s3://$bucket/mysql/" >&2; exit 1; }
else
  key="$which"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
echo "downloading s3://$bucket/$key"
aws s3 cp --only-show-errors "s3://$bucket/$key" "$tmp/dump"
if [[ "$key" == *.gz ]]; then gunzip -c "$tmp/dump" > "$tmp/dump.sql"; else mv "$tmp/dump" "$tmp/dump.sql"; fi
grep -q "Dump completed" "$tmp/dump.sql" || { echo "backup file is incomplete" >&2; exit 1; }

if [[ "$yes" != "-y" ]]; then
  read -r -p "This overwrites database 'campus' with $key. Continue? [y/N] " answer
  [[ "$answer" == y ]] || { echo "aborted"; exit 1; }
fi

echo "restoring into $ns/mysql-0 as admin"
kubectl -n "$ns" exec -i mysql-0 -c mysql -- bash -c \
  'MYSQL_PWD="$(cat /run/secrets/mysql/admin-password)" mysql -h127.0.0.1 -uadmin' < "$tmp/dump.sql"

count="$(kubectl -n "$ns" exec mysql-0 -c mysql -- bash -c \
  'MYSQL_PWD="$(cat /run/secrets/mysql/admin-password)" mysql -h127.0.0.1 -uadmin -N -e "SELECT COUNT(*) FROM campus.items"')"
echo "restore ok: campus.items has $count rows"
