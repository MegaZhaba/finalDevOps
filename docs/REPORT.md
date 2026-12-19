# CSS4003 · Final Project Report — Islam Uzakov

> Fill every `<…>` with evidence (screenshot in `docs/img/`, command output as text, or a link
> to a file / commit / PR / workflow run), then export to PDF. The commands that produce each
> piece of evidence are in [RUNBOOK.md §5](RUNBOOK.md#5-demo--evidence-script--7-min).

| | |
|---|---|
| Student | Islam Uzakov |
| Repository | https://github.com/MegaZhaba/finalDevOps |
| Final commit / tag | tag [`final`](https://github.com/MegaZhaba/finalDevOps/tree/final) on `main` (the merge commit of this line); app release [`v1.0.0`](https://github.com/MegaZhaba/finalDevOps/releases/tag/v1.0.0) → `58e8a19` |
| Track | AWS (Learner Lab) |
| Demo video | [part 1](https://drive.google.com/file/d/1zUk9OEGQoPedZwGiHULrtCWP8sRKunda/view) (12:25, RUNBOOK §5 items 1–6, 9–15) · [part 2](https://drive.google.com/file/d/1Chu9y3nOBA16lZawqsYRoULfff05p-Ki/view) (2:26, node failure drill after the fixes) · [folder](https://drive.google.com/drive/folders/1wRBWn1ONvkoLJVkPmriNui0ehc3meeap) |
| Live URL (if still running) | http://app.54.144.231.16.nip.io (Grafana: http://grafana.54.144.231.16.nip.io) — new Elastic IP after the destroy + apply in §13 |

## 0. My variant

| Field | My value | Where it is applied |
|---|---|---|
| theme | Robotics parts | [variant.env](../variant.env), `APP_NAME` in [k8s/base/app/kustomization.yaml](../k8s/base/app/kustomization.yaml), fields `part_number`/`quantity` in [app/db.py](../app/db.py), README title |
| resource_prefix | dv-islam-uzakov-3435 | [terraform/variables.tf](../terraform/variables.tf) → every resource name; node names; `/dv-islam-uzakov-3435/*` SSM; log group. Evidence: [EC2](evidence/ec2-instances.txt), [S3](evidence/s3-security-and-lifecycle.json), [ECR](evidence/ecr-images.txt), [SSM](evidence/ssm-parameter-names.txt) |
| vpc_cidr | 10.31.0.0/16 | [terraform/network.tf](../terraform/network.tf); public `10.31.1.0/24`, private `10.31.2.0/24` ([terraform output](evidence/terraform-output.txt)) |
| db_engine | mysql | [k8s/base/mysql/statefulset.yaml](../k8s/base/mysql/statefulset.yaml) (MySQL 8.4.13) |
| clickhouse_required | no | not deployed; driver excluded from [requirements.aws-mysql.txt](../requirements.aws-mysql.txt) |
| cluster | k3s-2-nodes | [terraform/compute.tf](../terraform/compute.tf); [kubectl get nodes -o wide](evidence/nodes-workloads.txt): `-server` (role=server, 10.31.1.125) and `-agent` (role=db, 10.31.2.159, no public IP), both Ready, k3s v1.34.13 |
| logging_stack | cloud-logging-fluentbit | [platform/fluent-bit-values.yaml](../platform/fluent-bit-values.yaml), [terraform/logs.tf](../terraform/logs.tf) |
| password_min_length | 14 | [01-roles.sh](../k8s/base/mysql/01-roles.sh) `validate_password.length`, [policy.cnf](../k8s/base/mysql/policy.cnf), app `PASSWORD_MIN_LENGTH`, [ci/password-cases.txt](../ci/password-cases.txt) |
| password_require_symbol | yes | `validate_password.special_char_count = 1`, app `PASSWORD_REQUIRE_SYMBOL=yes` |
| hpa_cpu_target | 70 | [k8s/base/app/hpa.yaml](../k8s/base/app/hpa.yaml) |
| alert_error_rate_pct | 3 | `CampusHighErrorRate` in [prometheusrule.yaml](../k8s/base/monitoring/prometheusrule.yaml) |
| alert_p95_ms | 400 | `CampusHighLatencyP95` in [prometheusrule.yaml](../k8s/base/monitoring/prometheusrule.yaml) |
| backup_cron_utc | 57 1 * * * | [k8s/base/backup/cronjob.yaml](../k8s/base/backup/cronjob.yaml) |
| backup_retention_days | 30 | lifecycle rule in [terraform/s3.tf](../terraform/s3.tf) |

## 1. Architecture

Diagram: [README → Architecture](../README.md#architecture), exported as PNG:

![Architecture](img/00-architecture.png)

Two Ubuntu VMs in my own VPC `10.31.0.0/16` form a k3s cluster. The server sits in the
public subnet behind an Elastic IP and runs Traefik (the only internet-facing entry,
ports 80/443), the monitoring stack, External Secrets and the CI runner; it is also the
NAT for the private subnet. The agent sits in the private subnet without a public IP and
runs MySQL (StatefulSet + PVC) next to app replicas. Images come from ECR, secrets from SSM
Parameter Store, backups and attachments go to S3, logs to CloudWatch — all with the EC2
instance role, so there are no cloud keys anywhere.

## 2. Linux operations

- Scripts: [ops/backup.sh](../ops/backup.sh), [ops/restore.sh](../ops/restore.sh), [ops/healthcheck.sh](../ops/healthcheck.sh) — `set -euo pipefail`, usage, exit codes 0/1/2.
- Schedule `57 1 * * *`: [cronjob.yaml](../k8s/base/backup/cronjob.yaml); manual run `kubectl create job --from=cronjob/mysql-backup` → `upload ok: s3://dv-islam-uzakov-3435-backups/mysql/campus-<UTC>.sql.gz` ([backup-restore](evidence/backup-restore.txt)); scheduled run: `job.batch/mysql-backup-29960757` at **01:57:00 UTC** → `upload ok: …/campus-20261219T015700Z.sql.gz` ([kubectl get cronjob,jobs + logs](evidence/scheduled-backup.txt))
- VM bootstrap: [templates/server.sh](../terraform/templates/server.sh), [templates/agent.sh](../terraform/templates/agent.sh) (user data)
- Evidence: [ops/healthcheck.sh $APP --k8s](evidence/healthcheck-k8s.txt) → 8/8 OK (healthz, readyz, version, nodes, rollout 2/2, mysql-0, 2 ExternalSecrets synced); [tail /var/log/bootstrap.log](evidence/bootstrap-log-and-nodes.txt) → `== bootstrap done 2026-12-19T00:01:11Z`
- Troubleshooting section: [README#troubleshooting](../README.md#troubleshooting)

## 3. Git workflow

- Branch protection (set by [ops/github-setup.sh](../ops/github-setup.sh), [output](evidence/github-setup.txt)): PR required, 9 required checks, strict (up to date), `enforce_admins: true`, no force-push/deletion; fork PRs need approval (`all_external_contributors`).

  ![Branch protection rule for main](img/10-branch-protection-main.png)
- PRs (also [#40](https://github.com/MegaZhaba/finalDevOps/pull/40) kubelet memory reservation): [closed PRs](https://github.com/MegaZhaba/finalDevOps/pulls?q=is%3Apr+is%3Amerged) — 16 merged (incl. deploy fixes [#35](https://github.com/MegaZhaba/finalDevOps/pull/35) S3 under the Learner Lab SCP, [#36](https://github.com/MegaZhaba/finalDevOps/pull/36) runner KUBECONFIG, [#37](https://github.com/MegaZhaba/finalDevOps/pull/37) Traefik HA, [#38](https://github.com/MegaZhaba/finalDevOps/pull/38) node-exporter SG)
- Releases: [v1.0.0](https://github.com/MegaZhaba/finalDevOps/releases/tag/v1.0.0) (approved [release run](https://github.com/MegaZhaba/finalDevOps/actions/runs/50417406440)) + [CHANGELOG.md](../CHANGELOG.md). v0.1.0 and v0.2.0 are CHANGELOG sections only: `<no git tags / GitHub Releases exist for them>`
- gitleaks on full history: [gitleaks job, CI on main 8698dd9](https://github.com/MegaZhaba/finalDevOps/actions/runs/50421707455/job/155573362112) — pass

## 4. Cloud & network

- VPC / subnets ([terraform output](evidence/terraform-output.txt)): `vpc-008d53dfc045ed6a9` 10.31.0.0/16; public `subnet-032ad7eab1e15ac68 10.31.1.0/24`, private `subnet-093548ce33c126158 10.31.2.0/24`
- Firewall rules ([security.tf](../terraform/security.tf)):

| Rule | Source | Port | Why |
|---|---|---|---|
| server HTTP | 0.0.0.0/0 | 80/tcp | Traefik ingress |
| server HTTPS | 0.0.0.0/0 | 443/tcp | Traefik ingress |
| server SSH | admin IP /32 (optional; default none) | 22/tcp | shells go through SSM instead |
| server ← agent | sg-agent | all | k3s API 6443, kubelet 10250, flannel 8472/udp, NAT forwarding |
| agent ← server | sg-server | 10250/tcp | kubelet (logs, exec, metrics) |
| agent ← server | sg-server | 8472/udp | flannel VXLAN pod network |
| agent ← server | sg-server | 9100/tcp | node-exporter (hostNetwork) for Prometheus — added in [#38](https://github.com/MegaZhaba/finalDevOps/pull/38); before it the agent target was always down |
| MySQL 3306 | — | — | not opened anywhere; ClusterIP + NetworkPolicy |

- DB not public ([output](evidence/db-not-public.txt)): `nc -vz -w 5 54.146.85.93 3306` → `Operation timed out`; agent has no public IP ([EC2](evidence/ec2-instances.txt): `dv-islam-uzakov-3435-k3s-agent  10.31.2.159  None`)
- No keys on VMs ([output](evidence/no-keys.txt)): `aws sts get-caller-identity` on the server → `assumed-role/LabRole/i-0e0061af3159a3b9c`; `~/.aws` of the runner user holds only the CLI cache dir `cli/`, no `credentials`/`config`; no Kubernetes Secret has `aws_access*`/`aws_secret*` keys

## 5. Docker & registry

- [Dockerfile](../Dockerfile): multi-stage, non-root; final image **351 MB uncompressed on the node (`docker images`), 87 MB compressed in ECR**; the pre-optimisation image `8b5ead5` is 487 MB / 116 MB in the same registry; runs as `uid=10001(app)` ([evidence](evidence/image-and-prometheus.txt))
- Registry ([aws ecr describe-images](evidence/ecr-images.txt)): one tag per git SHA from **cd**, `v1.0.0` added by **release** to the same digest as `58e8a19` (no rebuild)

## 6. Orchestration (cluster)

- Cluster (k3s-2-nodes): [kubectl get nodes -o wide](evidence/nodes-workloads.txt) ; manifests: [k8s/](../k8s/)
- [kubectl get deploy,sts,svc,ingress,hpa,pvc,cronjob -n campus](evidence/k8s-workloads.txt): campus-app 2/2, mysql 1/1 (PVC 5Gi on the agent), ingress via Traefik, HPA 2–6 @ 70 %, CronJob `57 1 * * *`
- Probes and limits: [deployment.yaml](../k8s/base/app/deployment.yaml)
- HPA at 70 % scaling under load ([output](evidence/hpa.txt)): 40 clients for 150 s from the laptop → `cpu: 3%/70%` 2 replicas → `169%/70%` 5 → `83%/70%` **6 (max)** → settles at ~65 %; `requests: 13408, non-2xx: 0`
- Node failure drill: `kubectl drain` of the server while `load.sh` (10 clients from the laptop) ran:
  - run 1 ([output](evidence/node-drain-run1.txt)): `non-2xx: 530` of 2205 — the single k3s Traefik replica was evicted → [#37](https://github.com/MegaZhaba/finalDevOps/pull/37) (2 replicas, PDB, anti-affinity).
  - run 2 after #37 ([output](evidence/node-drain-run2.txt)): `non-2xx: 268` of 755, then the agent went **NotReady** and needed a reboot: right after the HPA test 6 app replicas + Traefik, CoreDNS, ESO moved onto the 2 GB t3.small (no swap, allocatable = capacity) and memory ran out → [#40](https://github.com/MegaZhaba/finalDevOps/pull/40) (kubelet `system-reserved`/`kube-reserved` 256Mi each, `eviction-hard memory.available<150Mi`; agent allocatable 1.86 → 1.21 GiB), applied by the rebuild in §13.
  - **run 3 after #37 + #40** ([output](evidence/node-drain-run3-after-fix.txt), recorded in demo part 2): server drained, app pod and Traefik moved to the agent, `/info` answered during the drain, `requests: 2614, HTTP 200: 2555, HTTP 000: 58, HTTP 500: 1` → **`non-2xx: 59` (2.3 %)**, both nodes stayed Ready ([after](evidence/nodes-after-drill.txt)).
  - Not zero yet, cause not measured. Hypothesis: the errors fall in the seconds when the drained node's Traefik replica and the single CoreDNS replica are replaced; to check with per-request timestamps, then 2 CoreDNS replicas / Traefik termination grace. After the drill both Traefik replicas ended on the server (preferred anti-affinity, agent near its allocatable): rebalance with `rollout restart`. `<re-run for non-2xx: 0>`
- Rolling update with zero errors: `rollout restart` under load → `requests: 6845, HTTP 200: 6845, non-2xx: 0` ([run 1](evidence/rolling-update-zero-errors-run1.txt)) and `1326 / non-2xx: 0` with load from the laptop ([run 3, in the video](evidence/rolling-update-zero-errors.txt)); [rollout history](evidence/k8s-workloads.txt) shows one revision per deploy (`deploy <sha> by MegaZhaba`, `deploy v1.0.0`)
- Rollback ([output](evidence/rollback.txt)): `ops/rollback.sh v1.0.0` → image `8698dd9…` → `v1.0.0`; `ops/rollback.sh` (previous revision) → back to `8698dd9…`; Actions **rollback** with tag `v1.0.0`: [run](https://github.com/MegaZhaba/finalDevOps/actions/runs/50425647884) (approved on `production`)

## 7. Database: roles, policy, backups

- MySQL 8.4.13, StatefulSet on the private agent ([k8s/base/mysql](../k8s/base/mysql/))
- Roles and grants: [01-roles.sh](../k8s/base/mysql/01-roles.sh) + [ops/db-prove-privileges.sh](evidence/db-privileges.txt): `app_ro INSERT` → ERROR 1142, `app_rw DROP TABLE` / `CREATE TABLE` → ERROR 1142, `app_rw INSERT/DELETE` work
- Password policy in DB ([same output](evidence/db-privileges.txt)): `validate_password.length 14`, `special_char_count 1`, `mixed_case_count 1`, `number_count 1`, `policy MEDIUM`; weak password → `ERROR 1819 (HY000) … does not satisfy the current policy requirements`
- Policy via `/api/admin/check-password`: [password-policy job, CI on main 8698dd9](https://github.com/MegaZhaba/finalDevOps/actions/runs/50421707455/job/155573362008) — pass
- Backups in S3 ([output](evidence/backup-restore.txt)): `aws s3 ls …/mysql/` lists the `campus-<UTC>.sql.gz` dumps; retention 30 days: lifecycle rule `expire-mysql-backups-after-30-days` on prefix `mysql/` ([get-bucket-lifecycle-configuration](evidence/s3-security-and-lifecycle.json))
- Restore test ([output](evidence/backup-restore.txt)): 7 rows → backup → all deleted through the API (0) → `ops/restore.sh latest -y` → `restore ok: campus.items has 7 rows` → API returns the same 7 part numbers
- ClickHouse: not required by the variant.

## 8. Secret management

- Where: SSM Parameter Store `/dv-islam-uzakov-3435/*` (SecureString): [8 parameter names, no values](evidence/ssm-parameter-names.txt); values generated by [ops/secrets-bootstrap.sh](evidence/secrets-bootstrap.txt), never printed
- How they reach pods: External Secrets ([externalsecrets.yaml](../k8s/base/secrets/externalsecrets.yaml)): [kubectl get externalsecret,clustersecretstore -A](evidence/k8s-workloads.txt) → `campus-app-secrets`, `mysql-secrets` `SecretSynced True` from `ClusterSecretStore aws-ssm`
- Rotation ([output](evidence/rotation.txt)): `ops/rotate-secret.sh app_rw` (dual password → SSM → ESO force sync → rollout → old password discarded) under load → `requests: 2019, non-2xx: 0` (load from the laptop; 8981 / 0 in an earlier run)
- Nothing in git/images: [gitleaks job](https://github.com/MegaZhaba/finalDevOps/actions/runs/50421707455/job/155573362112) pass; `docker history --no-trunc <image> | grep -ciE 'secret|password|aws_access|token'` → `0` ([evidence](evidence/image-and-prometheus.txt))

## 9. Security checks (CI gates)

| Gate | Tool | Workflow file | Blocking? |
|---|---|---|---|
| Secrets | gitleaks 8.21 (full history) | [ci.yml](../.github/workflows/ci.yml) `gitleaks` | yes (required check) |
| Image | Trivy 0.71 image, HIGH/CRITICAL | `build-scan` | yes |
| Dependencies | pip-audit 2.9 `--strict` | `pip-audit` | yes |
| IaC | Trivy config (Terraform, K8s, Dockerfile) | `iac-scan` | yes |
| Password policy | [check-password-policy.sh](../ops/check-password-policy.sh) | `password-policy` | yes |

- A PR blocked by a security gate and its fix: [#41](https://github.com/MegaZhaba/finalDevOps/pull/41) (demonstration, closed without merge). Commit `8159679` pins `requests==2.25.1` → [CI run](https://github.com/MegaZhaba/finalDevOps/actions/runs/50430785477): **pip-audit** `Found 13 known vulnerabilities in 3 packages` (requests PYSEC-2023-74 …, its old idna and urllib3) and **build-scan** Trivy `Total: 6 (HIGH: 6)` → both required checks fail, merge blocked ([findings](evidence/security-gate-findings.txt)). Fix commit `d8108df` bumps to `requests==2.34.2` → [CI run](https://github.com/MegaZhaba/finalDevOps/actions/runs/50431395584): all 9 checks pass.
- Also blocked: Dependabot [#7](https://github.com/MegaZhaba/finalDevOps/pull/7) (python 3.12 → 3.15-slim) fails `build-scan` because the image no longer builds (`pydantic-core` has no 3.15 wheel); not merged.
- Accepted exceptions: inline `#trivy:ignore:<ID>` with reasons in [terraform/](../terraform/) — public 80/443 on the ingress (AVD-AWS-0107), egress for pulls/NAT (AVD-AWS-0104), AWS-managed encryption instead of $1/month CMKs (AVD-AWS-0132/0033/0017/0098), no S3 access-log bucket (AVD-AWS-0089).

## 10. Monitoring

- Prometheus targets ([API output](evidence/image-and-prometheus.txt)): campus-app 2/2, mysql 1/1, kube-state-metrics 1/1, kubelet 6/6, apiserver, coredns, alertmanager, operator all up; node-exporter was **1/2** (agent blocked by its SG) → **2/2** after [#38](https://github.com/MegaZhaba/finalDevOps/pull/38)
- Dashboard JSON: [monitoring/grafana/campus-platform.json](../monitoring/grafana/campus-platform.json), live after the rebuild (last 1 h: the drain drill at 02:30 UTC is the spike):

  ![Grafana dashboard](img/11-grafana-dashboard.png)

- Alert rules loaded in Grafana from the PrometheusRule (9 rules, all Normal at rest):

  ![Grafana alert rules](img/12-grafana-alert-rules.png)
- Alert rules: [prometheusrule.yaml](../k8s/base/monitoring/prometheusrule.yaml) (3 % errors, 400 ms p95, + 7 more), unit-tested by [alerts-test.yaml](../monitoring/tests/alerts-test.yaml)
- Fired on purpose ([output](evidence/alert-mysqldown.txt)): `kubectl -n campus scale sts/mysql --replicas=0` → `MySQLDown pending` … **`MySQLDown firing` at +140 s** (Prometheus API; +80 s in an earlier run) → scaled back to 1

## 11. Logging

- Fluent Bit → CloudWatch Logs `/dv-islam-uzakov-3435/k8s/pods`, retention **14 days** (why: [ADR 0005](adr/0005-logging-fluent-bit-cloudwatch.md))
- Query tracing one request_id ([output](evidence/trace-request.txt)): `X-Request-ID: trace-1797645036` → Logs Insights on `/dv-islam-uzakov-3435/k8s/pods` returns `POST /api/items 201 9.2 ms` from pod `campus-app-7b8d896fc-sggjh` and `GET /api/items 200 2.6 ms` from pod `campus-app-7b8d896fc-c5lq9` — same request_id, both app pods

## 12. CI/CD

- Workflows: [ci](../.github/workflows/ci.yml), [cd](../.github/workflows/cd.yml), [release](../.github/workflows/release.yml), [rollback](../.github/workflows/rollback.yml), [platform](../.github/workflows/platform.yml)
- Runs: [PR #35 CI](https://github.com/MegaZhaba/finalDevOps/actions/runs/50415516030) · main deploy [cd 58e8a19](https://github.com/MegaZhaba/finalDevOps/actions/runs/50417184959), [cd 8698dd9](https://github.com/MegaZhaba/finalDevOps/actions/runs/50421818540) · tag release with approval [release v1.0.0](https://github.com/MegaZhaba/finalDevOps/actions/runs/50417406440) · [platform](https://github.com/MegaZhaba/finalDevOps/actions/runs/50416250368) (approved; first attempt [failed](https://github.com/MegaZhaba/finalDevOps/actions/runs/50415841512), fixed by [#36](https://github.com/MegaZhaba/finalDevOps/pull/36))
- Rollback: [rollback workflow → v1.0.0](https://github.com/MegaZhaba/finalDevOps/actions/runs/50425647884) (approved on `production`)
- Screenshots: [platform run](img/03-run-platform-success.png), [cd run](img/04-run-cd.png), [release run](img/05-run-release-v1.0.0.png), [GitHub Release](img/06-github-release-v1.0.0.png), [Actions list](img/09-actions-runs.png), [PR #35](img/07-pr-35-s3-fix.png), [PR #36](img/08-pr-36-runner-fix.png); all run links: [evidence/links.txt](evidence/links.txt)
- Cloud auth from CI: self-hosted runner on the server with LabInstanceProfile ([ADR 0006](adr/0006-cd-self-hosted-runner.md)) — no AWS keys in GitHub secrets.

## 13. Infrastructure as code

- Layout: [terraform/](../terraform/) — network, security, compute (+ user data), iam, ecr, s3, ssm, logs, budget
- Clean plan after apply: [terraform plan -detailed-exitcode](evidence/terraform-plan-clean.txt) → `No changes`, `exit=0`; again after the rebuild ([output](evidence/terraform-plan-clean-after-rebuild.txt)) → `exit=0`. First apply on Learner Lab failed on S3 ([log](evidence/terraform-apply-s3-scp-error.log): SCP denies `s3:GetBucketObjectLockConfiguration`), fixed by [#35](https://github.com/MegaZhaba/finalDevOps/pull/35) (`awscc_s3_bucket`)
- Destroy + apply from zero (2026-12-19, to roll out [#40](https://github.com/MegaZhaba/finalDevOps/pull/40)): DB dump saved off-cluster first → buckets emptied (COST.md) → [`terraform destroy`](evidence/terraform-destroy.log) **02:12:02 → 02:16:26 UTC, 45 destroyed**, no leftover volumes/EIPs/instances → [`terraform apply`](evidence/terraform-apply-from-zero.log) **02:16:39 → 02:18:07 UTC, 45 added** → bootstrap done 02:18:29 (both nodes Ready ~02:19) → [secrets](evidence/secrets-bootstrap-after-rebuild.txt), runner, `github-setup.sh`, [platform](https://github.com/MegaZhaba/finalDevOps/actions/runs/50431054501) (approved), [cd re-run](https://github.com/MegaZhaba/finalDevOps/actions/runs/50429827225) → [restore + healthcheck](evidence/restore-and-healthcheck-after-rebuild.txt): `restore ok: campus.items has 8 rows` (same 8 as before destroy), 8/8 OK. ~25 min from destroy to a healthy app with data.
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
- Destroyed: once on 2026-12-19 02:12–02:16 UTC as part of the rebuild ([log](evidence/terraform-destroy.log)); final teardown: `<terraform destroy output + date>` (empty the buckets first, see [COST.md](COST.md#teardown))

## 16. Reflection

- **Hardest:** Making the platform survive a node failure on small Learner Lab VMs. The first drain lost 24% of requests because Traefik had a single replica. The second hung the 2 GB agent: all pods moved there, and it had no swap or kubelet memory reservation. We also found that a security group blocked Prometheus from scraping the agent’s node-exporter. Adding Traefik replicas, reserving memory for kubelet, and fixing the security group brought errors down to 2.3% and stopped the agent from hanging. **Lesson:** test failure modes and monitoring, not just the happy path.
- **Next with more time:** I’d investigate the remaining 2.3% of errors during the drain, including timing requests and adding a second CoreDNS replica. I’d also try a larger agent or a three-node setup, make k3s highly available, and add cert-manager with Let’s Encrypt and point-in-time database recovery using binlogs.
