# CSS4003 · Final Project Report — Islam Uzakov

> Fill every `<…>` with evidence (screenshot in `docs/img/`, command output as text, or a link
> to a file / commit / PR / workflow run), then export to PDF. The commands that produce each
> piece of evidence are in [RUNBOOK.md §5](RUNBOOK.md#5-demo--evidence-script--7-min).

| | |
|---|---|
| Student | Islam Uzakov, `<student ID>` |
| Repository | https://github.com/`<you>`/dv-islam-uzakov-3435-campus-platform |
| Final commit / tag | `final` → `<commit SHA>` |
| Track | AWS (Learner Lab) |
| Demo video | `<link>` |
| Live URL (if still running) | `http://app.<eip>.nip.io` |

## 0. My variant

| Field | My value | Where it is applied |
|---|---|---|
| theme | Robotics parts | [variant.env](../variant.env), `APP_NAME` in [k8s/base/app/kustomization.yaml](../k8s/base/app/kustomization.yaml), fields `part_number`/`quantity` in [app/db.py](../app/db.py), README title |
| resource_prefix | dv-islam-uzakov-3435 | [terraform/variables.tf](../terraform/variables.tf) → every resource name; node names; `/dv-islam-uzakov-3435/*` SSM; log group. `<screenshot: EC2 / S3 / ECR lists>` |
| vpc_cidr | 10.31.0.0/16 | [terraform/network.tf](../terraform/network.tf); `<terraform output subnets>` |
| db_engine | mysql | [k8s/base/mysql/statefulset.yaml](../k8s/base/mysql/statefulset.yaml) (MySQL 8.4.13) |
| clickhouse_required | no | not deployed; driver excluded from [requirements.aws-mysql.txt](../requirements.aws-mysql.txt) |
| cluster | k3s-2-nodes | [terraform/compute.tf](../terraform/compute.tf); `<kubectl get nodes -o wide>` |
| logging_stack | cloud-logging-fluentbit | [platform/fluent-bit-values.yaml](../platform/fluent-bit-values.yaml), [terraform/logs.tf](../terraform/logs.tf) |
| password_min_length | 14 | [01-roles.sh](../k8s/base/mysql/01-roles.sh) `validate_password.length`, [policy.cnf](../k8s/base/mysql/policy.cnf), app `PASSWORD_MIN_LENGTH`, [ci/password-cases.txt](../ci/password-cases.txt) |
| password_require_symbol | yes | `validate_password.special_char_count = 1`, app `PASSWORD_REQUIRE_SYMBOL=yes` |
| hpa_cpu_target | 70 | [k8s/base/app/hpa.yaml](../k8s/base/app/hpa.yaml) |
| alert_error_rate_pct | 3 | `CampusHighErrorRate` in [prometheusrule.yaml](../k8s/base/monitoring/prometheusrule.yaml) |
| alert_p95_ms | 400 | `CampusHighLatencyP95` in [prometheusrule.yaml](../k8s/base/monitoring/prometheusrule.yaml) |
| backup_cron_utc | 57 1 * * * | [k8s/base/backup/cronjob.yaml](../k8s/base/backup/cronjob.yaml) |
| backup_retention_days | 30 | lifecycle rule in [terraform/s3.tf](../terraform/s3.tf) |

## 1. Architecture

Diagram: [README → Architecture](../README.md#architecture) `<export the Mermaid diagram as PNG>`

Two Ubuntu VMs in my own VPC `10.31.0.0/16` form a k3s cluster. The server sits in the
public subnet behind an Elastic IP and runs Traefik (the only internet-facing entry,
ports 80/443), the monitoring stack, External Secrets and the CI runner; it is also the
NAT for the private subnet. The agent sits in the private subnet without a public IP and
runs MySQL (StatefulSet + PVC) next to app replicas. Images come from ECR, secrets from SSM
Parameter Store, backups and attachments go to S3, logs to CloudWatch — all with the EC2
instance role, so there are no cloud keys anywhere.

## 2. Linux operations

- Scripts: [ops/backup.sh](../ops/backup.sh), [ops/restore.sh](../ops/restore.sh), [ops/healthcheck.sh](../ops/healthcheck.sh) — `set -euo pipefail`, usage, exit codes 0/1/2.
- Schedule `57 1 * * *`: [cronjob.yaml](../k8s/base/backup/cronjob.yaml); recent runs: `<kubectl -n campus get jobs>`
- VM bootstrap: [templates/server.sh](../terraform/templates/server.sh), [templates/agent.sh](../terraform/templates/agent.sh) (user data)
- Evidence: `<ops/healthcheck.sh $APP --k8s output>` ; `<tail /var/log/bootstrap.log>`
- Troubleshooting section: [README#troubleshooting](../README.md#troubleshooting)

## 3. Git workflow

- Branch protection: `<screenshot Settings → Branches>` (set by [ops/github-setup.sh](../ops/github-setup.sh))
- PRs: `<link to closed PRs>` — `<N>` merged
- Releases: `<links to v0.1.0, v0.2.0, v1.0.0>` + [CHANGELOG.md](../CHANGELOG.md)
- gitleaks on full history: `<link to the gitleaks job of the final CI run>`

## 4. Cloud & network

- VPC / subnets: `<terraform output subnets>`
- Firewall rules ([security.tf](../terraform/security.tf)):

| Rule | Source | Port | Why |
|---|---|---|---|
| server HTTP | 0.0.0.0/0 | 80/tcp | Traefik ingress |
| server HTTPS | 0.0.0.0/0 | 443/tcp | Traefik ingress |
| server SSH | admin IP /32 (optional; default none) | 22/tcp | shells go through SSM instead |
| server ← agent | sg-agent | all | k3s API 6443, kubelet 10250, flannel 8472/udp, NAT forwarding |
| agent ← server | sg-server | 10250/tcp | kubelet (logs, exec, metrics) |
| agent ← server | sg-server | 8472/udp | flannel VXLAN pod network |
| MySQL 3306 | — | — | not opened anywhere; ClusterIP + NetworkPolicy |

- DB not public: `<nc -vz -w 5 <eip> 3306 → timed out>` ; agent has no public IP `<EC2 screenshot>`
- No keys on VMs: `<aws sts get-caller-identity on a node → assumed-role/LabRole/i-…>` ; `<ls -la ~/.aws → no such file>`

## 5. Docker & registry

- [Dockerfile](../Dockerfile): multi-stage, non-root; final image **309 MB (≈ 72 MB compressed in ECR)**, was 446 MB; runs as `uid=10001(app)`
- Registry: `<aws ecr describe-images --repository-name dv-islam-uzakov-3435-campus-app → SHA + vX.Y.Z tags>`

## 6. Orchestration (cluster)

- Cluster (k3s-2-nodes): `<kubectl get nodes -o wide>` ; manifests: [k8s/](../k8s/)
- `<kubectl get deploy,svc,ingress,hpa,pvc -A>`
- Probes and limits: [deployment.yaml](../k8s/base/app/deployment.yaml)
- HPA at 70 % scaling under load: `<before/after kubectl get hpa>`
- Node failure drill: `<drain output + pods on the agent + load.sh non-2xx: 0>`
- Rolling update with zero errors + rollback: `<load.sh output + rollout history + rollback run>`

## 7. Database: roles, policy, backups

- MySQL 8.4.13, StatefulSet on the private agent ([k8s/base/mysql](../k8s/base/mysql/))
- Roles and grants: [01-roles.sh](../k8s/base/mysql/01-roles.sh) + `<ops/db-prove-privileges.sh output>`
- Password policy in DB: `<SHOW VARIABLES LIKE 'validate_password%'>` + `ERROR 1819` for a weak password
- Policy via `/api/admin/check-password`: `<password-policy CI job link>`
- Backups in S3: `<aws s3 ls s3://dv-islam-uzakov-3435-backups/mysql/>` ; retention 30 days: `<lifecycle rule screenshot>`
- Restore test: `<rows before → delete → ops/restore.sh latest → rows after>`
- ClickHouse: not required by the variant.

## 8. Secret management

- Where: SSM Parameter Store `/dv-islam-uzakov-3435/*` (SecureString) `<screenshot, values hidden>`
- How they reach pods: External Secrets ([externalsecrets.yaml](../k8s/base/secrets/externalsecrets.yaml)) `<kubectl get externalsecret -A>`
- Rotation: `<ops/rotate-secret.sh app_rw output + load.sh non-2xx: 0>`
- Nothing in git/images: gitleaks job `<link>` ; `<docker history … | grep -i secret → nothing>`

## 9. Security checks (CI gates)

| Gate | Tool | Workflow file | Blocking? |
|---|---|---|---|
| Secrets | gitleaks 8.21 (full history) | [ci.yml](../.github/workflows/ci.yml) `gitleaks` | yes (required check) |
| Image | Trivy 0.71 image, HIGH/CRITICAL | `build-scan` | yes |
| Dependencies | pip-audit 2.9 `--strict` | `pip-audit` | yes |
| IaC | Trivy config (Terraform, K8s, Dockerfile) | `iac-scan` | yes |
| Password policy | [check-password-policy.sh](../ops/check-password-policy.sh) | `password-policy` | yes |

- A PR blocked by a gate and its fix: `<PR link>`
- Accepted exceptions: inline `#trivy:ignore:<ID>` with reasons in [terraform/](../terraform/) — public 80/443 on the ingress (AVD-AWS-0107), egress for pulls/NAT (AVD-AWS-0104), AWS-managed encryption instead of $1/month CMKs (AVD-AWS-0132/0033/0017/0098), no S3 access-log bucket (AVD-AWS-0089).

## 10. Monitoring

- Prometheus targets up: `<Status → Targets: campus-app (2), mysql, node-exporter (2), kube-state-metrics>`
- Dashboard JSON: [monitoring/grafana/campus-platform.json](../monitoring/grafana/campus-platform.json) `<screenshot>`
- Alert rules: [prometheusrule.yaml](../k8s/base/monitoring/prometheusrule.yaml) (3 % errors, 400 ms p95, + 7 more), unit-tested by [alerts-test.yaml](../monitoring/tests/alerts-test.yaml)
- Fired on purpose: `<MySQLDown firing after scaling MySQL to 0>`

## 11. Logging

- Fluent Bit → CloudWatch Logs `/dv-islam-uzakov-3435/k8s/pods`, retention **14 days** (why: [ADR 0005](adr/0005-logging-fluent-bit-cloudwatch.md))
- Query tracing one request_id: `<ops/trace-request.sh output: same request_id, lines from both app pods>`

## 12. CI/CD

- Workflows: [ci](../.github/workflows/ci.yml), [cd](../.github/workflows/cd.yml), [release](../.github/workflows/release.yml), [rollback](../.github/workflows/rollback.yml), [platform](../.github/workflows/platform.yml)
- Runs: PR `<link>` · main deploy `<link>` · tag release with approval `<link>`
- Rollback: `<rollback workflow run link>`
- Cloud auth from CI: self-hosted runner on the server with LabInstanceProfile ([ADR 0006](adr/0006-cd-self-hosted-runner.md)) — no AWS keys in GitHub secrets.

## 13. Infrastructure as code

- Layout: [terraform/](../terraform/) — network, security, compute (+ user data), iam, ecr, s3, ssm, logs, budget
- Clean plan after apply: `<terraform plan -detailed-exitcode → "No changes", exit 0>`
- Destroy + apply from zero: `<recording / outputs with timestamps>`
- State: local, git-ignored (`*.tfstate`); remote S3 backend prepared in [backend.tf.example](../terraform/backend.tf.example)

## 14. Decisions (ADRs)

| # | Decision | Alternatives considered | Why |
|---|---|---|---|
| [0001](adr/0001-k3s-on-two-vms.md) | k3s on 2 EC2 VMs | EKS, 1-node k3s, kubeadm | variant, cost, Learner Lab IAM limits |
| [0002](adr/0002-nat-instance.md) | server as NAT instance | NAT Gateway, VPC endpoints | private DB node for $0 instead of ~$33/month |
| [0003](adr/0003-secrets-ssm-external-secrets.md) | SSM + External Secrets | Secrets Manager, CI sync, Sealed Secrets | free, keyless, automatic sync, zero-downtime rotation |
| [0004](adr/0004-backup-strategy.md) | mysqldump → S3, lifecycle retention | EBS snapshots, XtraBackup, PITR | simple, portable, restore provable |
| [0005](adr/0005-logging-fluent-bit-cloudwatch.md) | Fluent Bit → CloudWatch | Loki/Alloy, CloudWatch agent | variant, nothing to operate, request_id queries |
| [0006](adr/0006-cd-self-hosted-runner.md) | self-hosted runner + approval | OIDC, keys in secrets, Argo CD | no keys in GitHub under Learner Lab limits |

## 15. Cost and teardown

- Estimate: [COST.md](COST.md) ≈ $54/month 24/7, ≈ $23/month at 8 h/day; calculator `<link>`
- Destroyed: `<terraform destroy output + date>`

## 16. Reflection

- Hardest: `<e.g. keeping the database private while the node still needs internet → NAT instance; keyless CI under Learner Lab → self-hosted runner>`
- Next with more time: `<HA k3s (3 servers), Argo CD, cert-manager + Let's Encrypt, PITR with binlogs, per-pod IAM>`
