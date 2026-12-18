# 0003 — Secrets: SSM Parameter Store + External Secrets Operator

- Status: accepted
- Date: 2026-12-18

## Context
DB passwords (root, admin, app_rw, app_ro, exporter), `SECRET_KEY` and the Grafana admin
password must live in a cloud secret manager, reach pods without anyone copying them,
never appear in git/images/state/CI logs, and be rotatable.

## Decision
- **Store**: SSM Parameter Store `SecureString` (standard tier: free) under
  `/dv-islam-uzakov-3435/…`. Terraform creates **placeholders only**
  (`lifecycle.ignore_changes = [value]`); `ops/secrets-bootstrap.sh` writes random values.
- **Delivery**: External Secrets Operator, `ClusterSecretStore aws-ssm` authenticated by the
  node instance role (IMDSv2, hop limit 2), `refreshInterval: 1m` → Kubernetes `Secret`s.
- **Consumption**: mounted as files; the app reads `SECRET_KEY_FILE` / `DB_PASSWORD_FILE`,
  MySQL reads `MYSQL_ROOT_PASSWORD_FILE`.
- **Rotation**: `ops/rotate-secret.sh app_rw` uses MySQL dual passwords
  (`RETAIN CURRENT PASSWORD` → update SSM → ESO sync → rolling restart →
  `DISCARD OLD PASSWORD`), so no request fails during the change.

## Alternatives
| Option | Why not |
|---|---|
| Secrets Manager | $0.40/secret/month × 7; same features needed here |
| sync script in CI (`kubectl create secret`) | secrets would pass through the runner and could leak into logs |
| Sealed Secrets / SOPS in git | secret material (even encrypted) in a public repo; not "cloud secret manager" |

## Consequences
- + zero keys anywhere, free, rotation proven.
- − every pod on a node can use the node's role (no per-pod IAM in k3s without IRSA-like
  setup). Mitigated: the role only reads `/dv-islam-uzakov-3435/*` parameters.
