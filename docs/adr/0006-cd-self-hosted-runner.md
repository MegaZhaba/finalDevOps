# 0006 — CD: self-hosted runner with the instance role, approval for production

- Status: accepted
- Date: 2026-12-18

## Context
CD must build, push to ECR and deploy without long-lived cloud keys. AWS Academy Learner
Lab cannot create the IAM role GitHub OIDC needs, and its credentials expire every few hours.

## Decision
- A GitHub Actions **self-hosted runner** on the k3s server (`ops/install-runner.sh`). It
  gets AWS credentials from the instance role and has `kubectl` to the cluster.
- `ci` runs on GitHub-hosted runners for every PR (untrusted code never reaches the
  self-hosted runner: no `pull_request` trigger uses it).
- `cd` (after `ci` succeeds on `main`): build → push `:<git sha>` → `ops/deploy.sh`
  (automatic `rollout undo` if the rollout fails).
- `release` (tag `vX.Y.Z`): re-tag the tested SHA image (same digest) → **`production`
  environment with required reviewer** → deploy → GitHub Release from CHANGELOG.
- `rollback`: one workflow run.

## Alternatives
| Option | Why not |
|---|---|
| OIDC role (own account) | the right choice outside Learner Lab; the workflows would only swap the runner for `aws-actions/configure-aws-credentials` |
| access keys in GitHub secrets | long-lived keys, forbidden by the assignment |
| Argo CD (GitOps) | more memory on a t3.medium, more to explain; a good next step |

## Consequences
- + no AWS keys in GitHub; deploys work after every Learner Lab restart.
- − the runner shares the server node (CPU during builds) and must be re-registered if the
  VM is recreated (`terraform destroy/apply`).
