# 0002 — Private subnet egress through the k3s server (NAT instance)

- Status: accepted
- Date: 2026-12-18

## Context
The database node must be private (no public IP), but it still needs outbound internet:
k3s install, container images (Docker Hub, ECR), AWS APIs (S3 backups, SSM). A managed
NAT Gateway costs $0.045/hour + $0.045/GB (≈ $33/month idle) — more than both VMs'
storage and IP together.

## Decision
The server VM doubles as a NAT instance: `source_dest_check = false`, the private route
table sends `0.0.0.0/0` to the server's ENI, and a systemd unit + timer keeps an
`iptables MASQUERADE` rule for `10.31.2.0/24` (re-applied because docker and k3s rewrite
iptables).

## Alternatives
| Option | Why not |
|---|---|
| NAT Gateway | ~$33/month idle, against the free tier guide |
| VPC endpoints (ECR, S3, SSM, logs) | ~6 interface endpoints × $0.01/h ≈ $44/month; Docker Hub still unreachable |
| both VMs public | violates "DB never public" |

## Consequences
- + $0 extra, the agent stays private.
- − the server is a single point of failure for the agent's egress (not for in-cluster
  traffic). The server SG must allow all traffic from the agent SG (NAT), documented
  in `terraform/security.tf`.
