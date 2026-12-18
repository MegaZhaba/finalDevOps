# 0004 — MySQL backups: logical dumps to S3, retention by lifecycle

- Status: accepted
- Date: 2026-12-18

## Context
Variant: `backup_cron_utc = 57 1 * * *`, `backup_retention_days = 30`, db_engine mysql,
self-hosted. The data set is small (MBs). Restore must be demonstrable.

## Decision
- Kubernetes **CronJob** `mysql-backup` (`57 1 * * *`, `timeZone: Etc/UTC`,
  `concurrencyPolicy: Forbid`).
- `mysqldump --single-transaction` (consistent InnoDB snapshot without locking writers) as
  `admin`, gzip, upload to `s3://dv-islam-uzakov-3435-backups/mysql/` with the instance role.
  Two containers (mysql image dumps, aws-cli image uploads) both run `ops/backup.sh`, so the
  scheduled and the manual backup are the same code.
- **Retention in S3**, not in the job: lifecycle rule expires `mysql/` objects after 30 days
  (works even if the job is broken). Versioning on; old versions expire after 1 day.
- **Monitoring**: alert `MySQLBackupMissing` if no successful run in 26 h.
- **Restore**: `ops/restore.sh latest` (verified locally: 3 rows → delete → restore → 3 rows).

## Alternatives
| Option | Why not |
|---|---|
| EBS snapshots (DLM) | crash-consistent only, restore = new volume + reattach, harder to prove per table |
| Percona XtraBackup | physical, faster for big DBs; overkill for MBs, more tooling |
| binlog / PITR | best RPO; not required, adds complexity |

## Consequences
- RPO up to 24 h, RTO minutes. Dumps are portable and human-readable.
