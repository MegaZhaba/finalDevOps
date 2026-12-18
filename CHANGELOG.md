# Changelog

All notable changes. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
versions: [Semantic Versioning](https://semver.org/). Each version is a git tag `vX.Y.Z`
with a GitHub Release; the `release` workflow deploys it after approval.

## [Unreleased]

## [1.0.0]
### Added
- Monitoring: kube-prometheus-stack, ServiceMonitors for the app and mysqld-exporter,
  Grafana dashboard (RED, pods, HPA, nodes, MySQL via `app_ro`) stored as JSON in the repo.
- Alerts: 5xx rate > 3 %, p95 > 400 ms (variant), app down, pod restarts, MySQL down,
  connections, missing backup, node disk, node memory; promtool unit tests in CI.
- Logging: Fluent Bit DaemonSet → CloudWatch Logs (14-day retention), request_id tracing script.
- CD: self-hosted runner with the instance role; main → `:<sha>` deploy, tags → approved
  production release, one-click rollback, platform install workflow.
- Docs: README with architecture diagram, 6 ADRs, runbook, cost estimate, report.
### Changed
- Cloud image installs only the variant's drivers and drops pip: 446 MB → 309 MB (~72 MB compressed).

## [0.2.0]
### Added
- Terraform: VPC `10.31.0.0/16` (public/private subnets), least-privilege security groups,
  k3s server (NAT instance, Elastic IP) and private agent with user-data bootstrap, ECR,
  S3 buckets (30-day backup lifecycle), SSM secret placeholders, CloudWatch log group, budget.
- Kubernetes: app Deployment (2+ replicas, probes, limits, zero-downtime rollout), Service,
  Ingress, HPA at 70 % CPU, PDB.
- MySQL 8.4 StatefulSet on the private node; `admin`/`app_rw`/`app_ro` least privilege;
  `validate_password` length 14 + symbol; mysqld-exporter; NetworkPolicy.
- Secrets from SSM via External Secrets Operator; bootstrap and zero-downtime rotation scripts.
- Daily backup CronJob (`57 1 * * *` UTC) to S3, restore and healthcheck scripts.

## [0.1.0]
### Added
- Robotics parts theme: `part_number` and `quantity` fields, app name "Robotics Parts Inventory".
- Password policy from the variant (`PASSWORD_MIN_LENGTH=14`, `PASSWORD_REQUIRE_SYMBOL=yes`).
- CI security gates on every PR: gitleaks (full history), pip-audit, Trivy config and image
  scans (HIGH/CRITICAL fail), password-policy job, PR/issue templates, dependabot.
### Changed
- Local compose uses MySQL by default (variant `db_engine=mysql`).

[Unreleased]: ../../compare/v1.0.0...HEAD
[1.0.0]: ../../compare/v0.2.0...v1.0.0
[0.2.0]: ../../compare/v0.1.0...v0.2.0
[0.1.0]: ../../releases/tag/v0.1.0
