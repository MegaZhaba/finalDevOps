# 0005 — Logging: Fluent Bit → CloudWatch Logs

- Status: accepted
- Date: 2026-12-18

## Context
Variant `logging_stack = cloud-logging-fluentbit`. The app writes one JSON line per request
with a `request_id`. Logs from all pods must be searchable in one place, one request must
be traceable, and retention must be set. CloudWatch free tier: 5 GB.

## Decision
- Fluent Bit DaemonSet (Helm, both nodes) tails `/var/log/containers/*.log` (CRI parser),
  enriches with Kubernetes metadata and **merges the app's JSON** into top-level fields.
- Only namespaces `campus`, `kube-system`, `external-secrets`, `monitoring` are shipped.
- Output `cloudwatch_logs` → log group `/dv-islam-uzakov-3435/k8s/pods`, one stream per
  namespace.pod.container, auth by instance role. The group is created by Terraform with
  **retention 14 days** (enough to investigate an incident from the last sprint, keeps
  volume well under the 5 GB free tier; backups keep 30 days of data, logs need less).
- Trace query (Logs Insights), automated in `ops/trace-request.sh`:
  ```
  fields @timestamp, kubernetes.pod_name, method, path, status, duration_ms
  | filter request_id = "<id>" | sort @timestamp asc
  ```

## Alternatives
| Option | Why not |
|---|---|
| Loki + Alloy in cluster | not my variant; would also need memory on the small nodes |
| CloudWatch agent | less flexible filtering/enrichment for Kubernetes |

## Consequences
- + no log storage to operate, survives cluster destroy (until retention).
- − Logs Insights is billed per GB scanned (tiny here); logs leave the cluster through the NAT.
