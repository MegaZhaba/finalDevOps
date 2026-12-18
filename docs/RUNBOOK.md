# Runbook — dv-islam-uzakov-3435

Everything needed to build the platform from zero, operate it, demo it, and collect the
evidence for [REPORT.md](REPORT.md). Commands assume the repo root.

## 0. Prerequisites (laptop)

- Terraform ≥ 1.6, AWS CLI v2, `jq`, `gh` (GitHub CLI), Session Manager plugin for the AWS CLI.
- AWS credentials. **Learner Lab**: Start Lab → AWS Details → copy the credentials into
  `~/.aws/credentials` (they expire with the session; repeat each session).
- Own account instead: `terraform.tfvars` with `use_lab_instance_profile = false` and
  `budget_email = "…"`.

## 1. Infrastructure (Terraform)

```bash
cd terraform
terraform init
terraform apply                       # review the plan: ~45 resources, all named dv-islam-uzakov-3435-*
terraform output                      # server_public_ip, app_url, grafana_url, ecr_repository_url, ...
terraform plan -detailed-exitcode     # exit 0 = clean plan after apply (evidence)
cd ..
```

The VMs bootstrap themselves (`/var/log/bootstrap.log`): NAT, AWS CLI, ECR credential
provider, k3s server, token to SSM, agent join. Check after ~6 minutes:

```bash
eval "$(terraform -chdir=terraform output -raw ssm_session_server)"   # SSM shell, no SSH
sudo kubectl get nodes -o wide -L role       # dv-islam-uzakov-3435-server (role=server), -agent (role=db)
```

## 2. Secrets

```bash
ops/secrets-bootstrap.sh                     # fills the 7 PLACEHOLDER parameters with random values
aws ssm get-parameters-by-path --path /dv-islam-uzakov-3435 --recursive --query 'Parameters[].Name'
```

## 3. GitHub

1. Create the repo from the template, push this history (`main` + branches), open the PRs in
   order (see "PR plan" in the hand-off notes) and merge them over several days.
2. Protection and environments (re-run with the full list once all checks exist):
   ```bash
   CHECKS="lint-test gitleaks pip-audit iac-scan build-scan password-policy" \
     ops/github-setup.sh <you>/dv-islam-uzakov-3435-campus-platform "$(terraform -chdir=terraform output -raw app_url)"
   ```
3. Self-hosted runner (Settings → Actions → Runners → New → copy the token), on the server:
   ```bash
   curl -fsSLO https://raw.githubusercontent.com/<you>/dv-islam-uzakov-3435-campus-platform/main/ops/install-runner.sh
   sudo bash install-runner.sh https://github.com/<you>/dv-islam-uzakov-3435-campus-platform <token>
   ```
4. Settings → Actions → General → "Require approval for all outside collaborators" (public
   repo + self-hosted runner: fork PRs must never run on it; our self-hosted jobs have no
   `pull_request` trigger anyway).

## 4. Platform and app

- Actions → **platform** → Run workflow (approve `production`) → ESO, monitoring, Fluent Bit.
- Merge anything to `main` → **cd** builds `:<sha>`, deploys, health-checks.
- `git tag v1.0.0 && git push origin v1.0.0` → **release**: approve → deploy → GitHub Release.

## 5. Demo / evidence script (≈ 7 min)

| # | Show | Command |
|---|---|---|
| 1 | App via URL, version, which pod served | `curl -s $APP/info \| jq` ; open `$APP/` and refresh (hostname changes) |
| 2 | Nodes and workloads | `kubectl get nodes -o wide -L role` ; `kubectl get deploy,sts,svc,ingress,hpa,pvc,cronjob -n campus` |
| 3 | Deploy through the pipeline | merge a small PR → Actions **cd** run → `kubectl -n campus rollout history deploy/campus-app` |
| 4 | Zero-error rolling update | terminal A: `ops/load.sh $APP/api/items 90 10` ; terminal B: `kubectl -n campus rollout restart deploy/campus-app` → `non-2xx: 0` |
| 5 | Rollback | Actions **rollback** (empty tag) or `ops/rollback.sh` ; show image before/after |
| 6 | HPA at 70 % | `ops/load.sh $APP/api/items 180 40` + `kubectl -n campus get hpa -w` (2 → 4+ replicas, back down after ~2 min) |
| 7 | Node failure drill | `kubectl drain dv-islam-uzakov-3435-server --ignore-daemonsets --delete-emptydir-data` while `ops/load.sh` runs → pods on the agent, app answers; `kubectl uncordon ...` |
| 8 | Dashboard | Grafana → Campus → "Robotics Parts Inventory — platform" |
| 9 | Alert fired on purpose | `kubectl -n campus scale sts/mysql --replicas=0` → after ~1–2 min `MySQLDown` (+ `CampusHighErrorRate` under load) firing in Grafana → Alerting / Prometheus `/alerts`; scale back to 1 |
| 10 | Log query for one request | `ops/trace-request.sh $APP` (prints the Logs Insights query and the lines from both pods) |
| 11 | DB least privilege + policy | `ops/db-prove-privileges.sh` |
| 12 | Backup + restore | `kubectl -n campus create job --from=cronjob/mysql-backup backup-now` ; `aws s3 ls s3://dv-islam-uzakov-3435-backups/mysql/` ; delete rows ; `ops/restore.sh latest -y` |
| 13 | Rotation | `ops/rotate-secret.sh app_rw` while `ops/load.sh` runs → `non-2xx: 0` |
| 14 | DB not public | from the laptop: `nc -vz -w 5 $EIP 3306` → timeout; agent has no public IP (`terraform output`) |
| 15 | No keys on nodes | on a node: `aws sts get-caller-identity` → assumed role; `ls ~/.aws` → nothing; `kubectl get secret -A` has no AWS keys |
| 16 | Destroy + apply | `terraform destroy` → `terraform apply` → steps 2–4 (record it) |

Notes:
- `ops/load.sh` against SQLite (local tests) shows 500s: the test engine shares one connection
  between threads. On MySQL the same load gives `non-2xx: 0` (tested: 2620 requests).
- Prometheus UI without an ingress: `kubectl -n monitoring port-forward svc/kps-kube-prometheus-stack-prometheus 9090`
  (through SSM port forwarding from the laptop).

## 6. Learner Lab session restarts

Instances are stopped when the session ends and start again with the next session. k3s,
the NAT timer and the runner are systemd services, so the cluster comes back by itself in
~2 minutes. The Elastic IP stays the same. Only the laptop credentials need refreshing.

## 7. Teardown

See [COST.md](COST.md#teardown). Before destroying: record the demo video.
