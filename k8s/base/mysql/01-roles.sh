#!/bin/bash
# Least-privilege roles + password policy for MySQL 8.4 (variant db_engine=mysql).
#
# Runs automatically once, on the first start with an empty data dir
# (/docker-entrypoint-initdb.d, sourced by the mysql entrypoint), and can be
# re-run at any time (idempotent), e.g. after a password rotation:
#   kubectl -n campus exec mysql-0 -c mysql -- bash /docker-entrypoint-initdb.d/01-roles.sh
#
#   admin    DDL + DML on campus.*  (migrations, backups, restores)
#   app_rw   SELECT/INSERT/UPDATE/DELETE on campus.*  (the app)
#   app_ro   SELECT on campus.*  (Grafana / reporting)
#   exporter PROCESS, REPLICATION CLIENT, performance_schema  (mysqld-exporter)
#
# Passwords come from /run/secrets/mysql (Secret synced from SSM), never from git.
SECRETS=/run/secrets/mysql
MIN_LENGTH="${PASSWORD_MIN_LENGTH:-14}"

if ! declare -F docker_process_sql > /dev/null; then
  # not inside the entrypoint (manual re-run): talk to the local server as root
  docker_process_sql() {
    MYSQL_PWD="$(cat "$SECRETS/root-password")" mysql --protocol=socket -uroot "$@"
  }
fi

pw() { # read a secret file and escape it for a single-quoted SQL literal
  sed "s/'/''/g; s/\\\\/\\\\\\\\/g" "$SECRETS/$1"
}

installed="$(docker_process_sql --database=mysql -N -e \
  "SELECT COUNT(*) FROM mysql.component WHERE component_urn = 'file://component_validate_password'")"
if [ "$installed" = "0" ]; then
  docker_process_sql --database=mysql -e "INSTALL COMPONENT 'file://component_validate_password'"
fi

docker_process_sql --database=mysql <<SQL
SET PERSIST validate_password.policy = 'MEDIUM';
SET PERSIST validate_password.length = $MIN_LENGTH;
SET PERSIST validate_password.special_char_count = 1;
SET PERSIST validate_password.mixed_case_count = 1;
SET PERSIST validate_password.number_count = 1;
SET PERSIST validate_password.check_user_name = ON;

CREATE DATABASE IF NOT EXISTS campus CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;

-- The schema is owned by admin (DDL); the app only reads/writes rows.
-- Matches app/db.py (Item): robotics parts.
CREATE TABLE IF NOT EXISTS campus.items (
  id              INTEGER      NOT NULL AUTO_INCREMENT,
  title           VARCHAR(200) NOT NULL,
  description     TEXT         NOT NULL,
  part_number     VARCHAR(64)  NOT NULL DEFAULT '',
  quantity        INTEGER      NOT NULL DEFAULT 0,
  created_at      DATETIME     NOT NULL,
  attachment_key  VARCHAR(300) NULL,
  attachment_name VARCHAR(200) NULL,
  attachment_type VARCHAR(100) NULL,
  PRIMARY KEY (id)
);

CREATE USER IF NOT EXISTS 'admin'@'%'    IDENTIFIED BY '$(pw admin-password)';
CREATE USER IF NOT EXISTS 'app_rw'@'%'   IDENTIFIED BY '$(pw app-rw-password)' WITH MAX_USER_CONNECTIONS 50;
CREATE USER IF NOT EXISTS 'app_ro'@'%'   IDENTIFIED BY '$(pw app-ro-password)' WITH MAX_USER_CONNECTIONS 10;
CREATE USER IF NOT EXISTS 'exporter'@'%' IDENTIFIED BY '$(pw exporter-password)' WITH MAX_USER_CONNECTIONS 3;

GRANT ALL PRIVILEGES ON campus.* TO 'admin'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON campus.* TO 'app_rw'@'%';
GRANT SELECT ON campus.* TO 'app_ro'@'%';
GRANT PROCESS, REPLICATION CLIENT ON *.* TO 'exporter'@'%';
GRANT SELECT ON performance_schema.* TO 'exporter'@'%';
FLUSH PRIVILEGES;
SQL
echo "01-roles.sh: policy (min length $MIN_LENGTH, symbol required) and roles applied"
