# 0001 — Kubernetes: k3s on two EC2 VMs

- Status: accepted
- Date: 2026-12-18

## Context
Variant `cluster = k3s-2-nodes`. The cluster must survive a node failure drill and fit
AWS Academy Learner Lab credits. EKS costs $0.10/hour for the control plane alone
(≈ $73/month) and needs IAM roles that Learner Lab cannot create.

## Decision
k3s `v1.34.13+k3s1` on two Ubuntu 24.04 VMs created by Terraform and bootstrapped only by
user data:
- **server** (t3.medium, public subnet, Elastic IP): control plane, Traefik ingress,
  monitoring, External Secrets, CI runner.
- **agent** (t3.small, private subnet, no public IP), label `role=db`: MySQL + app replicas.

The join token is never in user data or Terraform state: the server writes it to SSM
(SecureString) on first boot, the agent reads it with the instance role.

## Alternatives
| Option | Why not |
|---|---|
| EKS | $73/month control plane, IAM roles not allowed in Learner Lab |
| k3s 1 node | the variant needs 2 nodes; no node failure drill |
| kubeadm | more moving parts (etcd, CNI, certificates) for no gain here |

## Consequences
- + cheap (~$45/month 24/7), boots from zero in ~8 minutes, bundled Traefik,
  local-path storage, metrics-server, NetworkPolicy controller.
- − single control plane: if the server VM dies, the API is gone (pods on the agent keep
  serving through existing connections but the ingress is on the server). Accepted for a
  course project; a 3-server HA k3s would fix it.
- Node failure drill: drain the **server** node; app pods move to the agent, Traefik's
  ServiceLB DaemonSet keeps receiving traffic on the Elastic IP.
