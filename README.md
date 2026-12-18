# Robotics Parts Inventory — `dv-islam-uzakov-3435` campus platform

> CSS4003 DevOps 2 final project, "My Service in Production" (AWS track).
> The app (FastAPI) comes from the course template; this repository is the
> **platform around it**: AWS VPC and VMs with Terraform, a 2-node k3s cluster,
> self-hosted MySQL with roles and backups, secrets from SSM, CI security gates,
> CD with approval and rollback, Prometheus/Grafana alerts and central logs in
> CloudWatch.

| | |
|---|---|
| **Live app** | `http://app.<elastic-ip>.nip.io` (`terraform output app_url`) |
| **Grafana** | `http://grafana.<elastic-ip>.nip.io` (`terraform output grafana_url`) |
| **Demo video** | _link to the 3–5 min video_ |
| **Report** | [docs/REPORT.md](docs/REPORT.md) |
| **Decisions** | [docs/adr/](docs/adr/) |
| **Runbook** | [docs/RUNBOOK.md](docs/RUNBOOK.md) |

## My variant

All values live in one file, [`variant.env`](variant.env), and are applied here:

| Field | Value | Applied in |
|---|---|---|
| theme | Robotics parts | `APP_NAME`, `part_number`/`quantity` fields ([app/db.py](app/db.py)) |
| resource_prefix | `dv-islam-uzakov-3435` | every AWS name ([terraform/variables.tf](terraform/variables.tf)), node names, SSM paths, log group |
| vpc_cidr | `10.31.0.0/16` | [terraform/network.tf](terraform/network.tf): `10.31.1.0/24` public, `10.31.2.0/24` private |
| db_engine | mysql | [k8s/base/mysql/](k8s/base/mysql/) MySQL 8.4 StatefulSet |
| clickhouse_required | no | not deployed; ClickHouse driver left out of the image |
| cluster | k3s-2-nodes | [terraform/compute.tf](terraform/compute.tf): server + agent VM |
| logging_stack | cloud-logging-fluentbit | [platform/fluent-bit-values.yaml](platform/fluent-bit-values.yaml) → CloudWatch Logs |
| password_min_length | 14 | MySQL `validate_password.length` ([01-roles.sh](k8s/base/mysql/01-roles.sh)), app `PASSWORD_MIN_LENGTH`, [CI cases](ci/password-cases.txt) |
| password_require_symbol | yes | `validate_password.special_char_count=1`, app `PASSWORD_REQUIRE_SYMBOL` |
| hpa_cpu_target | 70 | [k8s/base/app/hpa.yaml](k8s/base/app/hpa.yaml) |
| alert_error_rate_pct | 3 | `CampusHighErrorRate` in [prometheusrule.yaml](k8s/base/monitoring/prometheusrule.yaml) |
| alert_p95_ms | 400 | `CampusHighLatencyP95` in [prometheusrule.yaml](k8s/base/monitoring/prometheusrule.yaml) |
| backup_cron_utc | `57 1 * * *` | [k8s/base/backup/cronjob.yaml](k8s/base/backup/cronjob.yaml) |
| backup_retention_days | 30 | S3 lifecycle in [terraform/s3.tf](terraform/s3.tf) |

## Architecture

```mermaid
flowchart LR
  user([User / browser]) -- "HTTP 80/443" --> eip

  subgraph aws["AWS us-east-1 · VPC 10.31.0.0/16"]
    subgraph pub["public subnet 10.31.1.0/24"]
      eip[Elastic IP] --> server
      subgraph server["VM dv-islam-uzakov-3435-server · k3s server · t3.medium"]
        traefik[Traefik ingress]
        app1[campus-app pod]
        mon[Prometheus · Alertmanager · Grafana]
        eso[External Secrets Operator]
        runner[GitHub Actions runner]
        nat[[NAT for the private subnet]]
      end
    end
    subgraph priv["private subnet 10.31.2.0/24 · no public IP"]
      subgraph agent["VM dv-islam-uzakov-3435-agent · k3s agent · t3.small"]
        app2[campus-app pod]
        mysql[(MySQL 8.4 StatefulSet + PVC)]
        backup[backup CronJob 01:57 UTC]
      end
    end
    fb[Fluent Bit DaemonSet on both nodes]
    ecr[(ECR dv-islam-uzakov-3435-campus-app)]
    ssm[(SSM Parameter Store SecureString)]
    s3b[(S3 …-backups · 30-day expiry)]
    s3f[(S3 …-files · attachments)]
    cw[(CloudWatch Logs · 14 days)]
  end

  traefik --> app1 & app2
  app1 & app2 -- "app_rw :3306" --> mysql
  mon -- "app_ro" --> mysql
  backup -- "mysqldump" --> mysql
  backup --> s3b
  app1 & app2 --> s3f
  eso -- "instance role" --> ssm
  fb --> cw
  agent -. "egress via NAT" .-> nat
  gh[GitHub: PR CI + security gates] -- "main / tag v*" --> runner
  runner -- "push :sha / :vX.Y.Z" --> ecr
  runner -- "kubectl apply" --> traefik
```

- **Public**: only the server's Elastic IP, ports 80/443 (Traefik). No SSH: shells go
  through SSM Session Manager.
- **Private**: the agent VM has no public IP. MySQL is a `ClusterIP` service with a
  NetworkPolicy; port 3306 is not open in any security group.
- **No keys anywhere**: nodes, pods (ESO, Fluent Bit, backup job, image pulls) and the CI
  runner all use the EC2 instance role via IMDSv2.

## Repository layout

```
app/, tests/            the service (template) + robotics parts fields + variant password policy
terraform/              VPC, subnets, SGs, 2 VMs (user data bootstrap), ECR, S3, SSM, CloudWatch, IAM
k8s/base/app            Deployment, Service, Ingress, HPA, PDB
k8s/base/mysql          StatefulSet, roles + password policy, exporter, NetworkPolicy
k8s/base/secrets        ExternalSecrets (SSM -> Kubernetes Secrets)
k8s/base/backup         backup CronJob
k8s/base/monitoring     ServiceMonitors, PrometheusRule, Grafana dashboard ConfigMap
k8s/platform            ClusterSecretStore, Grafana secret
k8s/overlays/prod       image tag set by CD
platform/               Helm values: External Secrets, kube-prometheus-stack, Fluent Bit
monitoring/             Grafana dashboard JSON + promtool alert tests
ops/                    backup, restore, healthcheck, deploy, rollback, secrets, runner, proofs
.github/workflows/      ci (PR gates), cd (main), release (tags), rollback, platform
docs/                   report, ADRs, runbook, cost
```

## Deploy from zero

Detailed version with expected output: [docs/RUNBOOK.md](docs/RUNBOOK.md).

```bash
# 0. AWS credentials on your laptop (Learner Lab: copy them from "AWS Details")
cd terraform && terraform init && terraform apply        # ~3 min, VMs bootstrap themselves (~5 min)
cd .. && ops/secrets-bootstrap.sh                        # random secrets into SSM (once)

# 1. self-hosted runner on the server (no AWS keys in GitHub)
aws ssm start-session --target <server-instance-id>      # see: terraform output ssm_session_server
sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/<you>/dv-islam-uzakov-3435-campus-platform/main/ops/install-runner.sh)" _ \
  https://github.com/<you>/dv-islam-uzakov-3435-campus-platform <registration-token>

# 2. platform (External Secrets, Prometheus/Grafana, Fluent Bit): Actions -> platform -> Run workflow
# 3. app: merge to main (CD deploys :<sha>) or push a tag vX.Y.Z (release, needs approval)
ops/healthcheck.sh "$(terraform -chdir=terraform output -raw app_url)"
```

## Operate

| Task | Command |
|---|---|
| Health | `ops/healthcheck.sh http://app.<ip>.nip.io --k8s` |
| Roll back | Actions → **rollback** → Run (empty = previous revision, or a tag) · or `ops/rollback.sh [tag]` |
| Scale | `kubectl -n campus scale deploy/campus-app --replicas=4` (HPA keeps 2–6 at 70 % CPU) |
| Backup now | `kubectl -n campus create job --from=cronjob/mysql-backup backup-manual` |
| Restore | `ops/restore.sh latest` |
| Rotate a password | `ops/rotate-secret.sh app_rw` |
| Follow a request | `ops/trace-request.sh http://app.<ip>.nip.io` |
| Prove DB privileges | `ops/db-prove-privileges.sh` |

## Troubleshooting

The app is down — work from the outside in:

```bash
ops/healthcheck.sh http://app.<ip>.nip.io --k8s     # which layer fails?
curl -sv http://app.<ip>.nip.io/readyz              # 503 = DB or S3 check failed (body says which)
kubectl get nodes -o wide                           # node NotReady? -> SSM into it: journalctl -u k3s(-agent) -e
kubectl -n campus get pods -o wide                  # CrashLoopBackOff / ImagePullBackOff / Pending
kubectl -n campus describe pod <pod>                # events: probes, image pull, scheduling
kubectl -n campus logs deploy/campus-app --tail=50  # JSON logs; CONFIG ERROR = missing secret/env
kubectl -n campus logs mysql-0 -c mysql --tail=50
kubectl -n campus get externalsecret                # SecretSyncedError -> SSM value/IAM
kubectl -n kube-system logs deploy/traefik --tail=50
# on a node (aws ssm start-session ...):
sudo ss -tlnp | grep -E ':80|:443|:6443'            # is Traefik / the API listening?
sudo journalctl -u k3s -e ; sudo cat /var/log/bootstrap.log
sudo iptables -t nat -S POSTROUTING                 # agent has no internet? NAT rule present?
```

| Symptom | Likely cause | Fix |
|---|---|---|
| `ImagePullBackOff` from ECR | credential provider missing on the node | check `/var/lib/rancher/credentialprovider/`, restart k3s |
| agent `NotReady` after a Learner Lab restart | NAT rules lost | `sudo systemctl start nat-masquerade` on the server |
| `/readyz` 503, `db: false` | MySQL down or wrong `app_rw` password | `kubectl -n campus logs mysql-0 -c mysql`, `get externalsecret` |
| ExternalSecret `SecretSyncedError` | SSM parameter missing / still `PLACEHOLDER` | `ops/secrets-bootstrap.sh` |

## Security

- CI on every PR (all required checks): ruff + pytest, shellcheck, **gitleaks** (whole history),
  **pip-audit**, **Trivy config** (Terraform, manifests, Dockerfile), **Trivy image**
  (fails on HIGH/CRITICAL), **password-policy** job, Terraform validate, kubeconform,
  promtool alert tests. Accepted IaC findings are annotated inline with a reason
  (`#trivy:ignore:<ID> <why>`).
- Image: multi-stage, non-root (uid 10001), read-only root filesystem in Kubernetes,
  ~72 MB compressed, tags = git SHA and semver, ECR tags immutable, `latest` never deployed.
- Secrets: only in SSM (SecureString); Terraform creates placeholders, values are set by a
  script; delivered by External Secrets as files; rotation without downtime.

## Cost and teardown

Estimate: [docs/COST.md](docs/COST.md) (≈ $54/month 24/7, ≈ $20/month at 8 h/day).
Teardown: `terraform destroy` removes everything (buckets and ECR are `force_destroy`).

## Local development

```bash
cp .env.example .env && docker compose up --build    # app + MySQL
make venv && make test && make lint
```
