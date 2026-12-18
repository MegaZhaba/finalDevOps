#!/usr/bin/env bash
# Evidence for the report: least privilege and the password policy, checked
# inside the MySQL pod (credentials come from the mounted Secret files).
#   app_ro  INSERT      -> must be DENIED   (ERROR 1142)
#   app_rw  DROP TABLE  -> must be DENIED   (ERROR 1142)
#   app_rw  INSERT/DELETE -> must WORK
#   weak password for a new user -> must be REJECTED by validate_password (ERROR 1819)
# Exit code: 0 if every expectation holds, 1 otherwise.
set -euo pipefail

usage() { echo "usage: $0 [-n namespace] [-p pod]" >&2; exit 2; }
ns=campus
pod=mysql-0
while getopts "n:p:h" opt; do
  case "$opt" in
    n) ns="$OPTARG" ;;
    p) pod="$OPTARG" ;;
    *) usage ;;
  esac
done

run() { # run <user> <secret-file> <sql>
  kubectl -n "$ns" exec "$pod" -c mysql -- bash -c \
    "MYSQL_PWD=\"\$(cat /run/secrets/mysql/$2)\" mysql -h127.0.0.1 -u$1 campus -e \"$3\"" 2>&1
}

failed=0
expect_denied() { # expect_denied <label> <output>
  if grep -qE "ERROR (1142|1044|1045)" <<< "$2"; then echo "PASS  $1 -> denied: $(grep -m1 ERROR <<< "$2")"
  else echo "FAIL  $1 -> was allowed: $2"; failed=1; fi
}

expect_denied "app_ro INSERT" "$(run app_ro app-ro-password "INSERT INTO items (title, description, created_at) VALUES ('x', '', NOW())" || true)"
expect_denied "app_rw DROP TABLE" "$(run app_rw app-rw-password "DROP TABLE items" || true)"
expect_denied "app_rw CREATE TABLE" "$(run app_rw app-rw-password "CREATE TABLE hack (id INT)" || true)"

out="$(run app_rw app-rw-password "INSERT INTO items (title, description, part_number, quantity, created_at) VALUES ('privilege-check', '', 'TEST-0', 0, NOW()); DELETE FROM items WHERE title = 'privilege-check'" || true)"
if grep -q ERROR <<< "$out"; then echo "FAIL  app_rw DML -> $out"; failed=1; else echo "PASS  app_rw INSERT/DELETE work"; fi

out="$(kubectl -n "$ns" exec "$pod" -c mysql -- bash -c \
  'MYSQL_PWD="$(cat /run/secrets/mysql/root-password)" mysql --protocol=socket -uroot -e "CREATE USER policy_probe IDENTIFIED BY '"'"'Short1!'"'"'"' 2>&1 || true)"
if grep -q "ERROR 1819" <<< "$out"; then echo "PASS  weak password rejected by the server: $(grep -m1 ERROR <<< "$out")"
else echo "FAIL  weak password was not rejected: $out"; failed=1; fi

echo "--- policy variables"
kubectl -n "$ns" exec "$pod" -c mysql -- bash -c \
  'MYSQL_PWD="$(cat /run/secrets/mysql/root-password)" mysql --protocol=socket -uroot -e "SHOW VARIABLES LIKE '"'"'validate_password%'"'"'"'
echo "--- grants"
for u in admin app_rw app_ro; do
  kubectl -n "$ns" exec "$pod" -c mysql -- bash -c \
    "MYSQL_PWD=\"\$(cat /run/secrets/mysql/root-password)\" mysql --protocol=socket -uroot -N -e \"SHOW GRANTS FOR '$u'@'%'\""
done
exit "$failed"
