#!/usr/bin/env bash
# MySQL backup to S3. Used by the CronJob (k8s/base/backup) and by hand.
#
#   backup.sh dump   <dir>   mysqldump -> <dir>/campus-<UTC>.sql.gz   (needs mysql client)
#   backup.sh upload <dir>   newest dump in <dir> -> s3://$BACKUP_BUCKET/mysql/  (needs aws cli)
#   backup.sh run    <dir>   dump + upload (one machine with both tools)
#
# Environment: MYSQL_HOST (mysql), MYSQL_USER (admin), MYSQL_PASSWORD_FILE,
#              DB_NAME (campus), BACKUP_BUCKET, BACKUP_PREFIX (mysql/)
# Exit codes: 0 ok, 1 failure, 2 usage.
set -euo pipefail

usage() {
  sed -n '2,10p' "$0" >&2
  exit 2
}
[[ $# -eq 2 ]] || usage
cmd="$1"
dir="$2"
MYSQL_HOST="${MYSQL_HOST:-mysql}"
MYSQL_USER="${MYSQL_USER:-admin}"
DB_NAME="${DB_NAME:-campus}"
BACKUP_PREFIX="${BACKUP_PREFIX:-mysql/}"

log() { echo "$(date -u +%FT%TZ) backup: $*"; }
die() { log "ERROR: $*" >&2; exit 1; }

dump() {
  [[ -n "${MYSQL_PASSWORD_FILE:-}" && -r "$MYSQL_PASSWORD_FILE" ]] || die "MYSQL_PASSWORD_FILE is not readable"
  mkdir -p "$dir"
  local file
  file="$dir/$DB_NAME-$(date -u +%Y%m%dT%H%M%SZ).sql"
  log "dumping $DB_NAME from $MYSQL_HOST as $MYSQL_USER"
  MYSQL_PWD="$(cat "$MYSQL_PASSWORD_FILE")" mysqldump -h "$MYSQL_HOST" -u "$MYSQL_USER" \
    --single-transaction --quick --routines --triggers --no-tablespaces --set-gtid-purged=OFF \
    --databases "$DB_NAME" > "$file.part"
  grep -q "Dump completed" "$file.part" || die "dump is incomplete"
  mv "$file.part" "$file"
  if command -v gzip > /dev/null; then gzip -9 "$file" && file="$file.gz"; fi
  log "dump ok: $file ($(du -h "$file" | cut -f1))"
}

upload() {
  [[ -n "${BACKUP_BUCKET:-}" ]] || die "BACKUP_BUCKET is not set"
  local file key
  file="$(find "$dir" -maxdepth 1 -name "$DB_NAME-*.sql*" -type f | sort | tail -1)"
  [[ -n "$file" ]] || die "no dump found in $dir"
  if [[ "$file" == *.sql ]] && command -v gzip > /dev/null; then gzip -9 "$file" && file="$file.gz"; fi
  key="$BACKUP_PREFIX$(basename "$file")"
  log "uploading $file -> s3://$BACKUP_BUCKET/$key"
  aws s3 cp --only-show-errors "$file" "s3://$BACKUP_BUCKET/$key"
  aws s3api head-object --bucket "$BACKUP_BUCKET" --key "$key" --query ContentLength --output text > /dev/null \
    || die "uploaded object not found"
  log "upload ok: s3://$BACKUP_BUCKET/$key"
}

case "$cmd" in
  dump) dump ;;
  upload) upload ;;
  run) dump && upload ;;
  *) usage ;;
esac
