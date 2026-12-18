#!/usr/bin/env bash
# Deploys one image tag (git SHA or semver) of campus-app to the cluster.
#   deploy.sh <tag>
# - refuses `latest` and tags that are not in ECR
# - renders k8s/overlays/prod with the tag, applies it, waits for the rollout
# - if the rollout fails, rolls back automatically and exits 1
set -euo pipefail

usage() { echo "usage: $0 <image-tag>" >&2; exit 2; }
[[ $# -eq 1 ]] || usage
tag="$1"
[[ "$tag" != latest ]] || { echo "refusing to deploy 'latest': use a git SHA or a semver tag" >&2; exit 2; }
here="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
. "$here/variant.env"
ns=campus
repo_name="$RESOURCE_PREFIX-campus-app"

account="$(aws sts get-caller-identity --query Account --output text)"
image="$account.dkr.ecr.$AWS_REGION.amazonaws.com/$repo_name:$tag"
aws ecr describe-images --region "$AWS_REGION" --repository-name "$repo_name" --image-ids "imageTag=$tag" > /dev/null \
  || { echo "image $image not found in ECR" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp -R "$here/k8s" "$here/ops" "$here/monitoring" "$work/"
cd "$work/k8s/overlays/prod"
kustomize edit set image "campus-app=$image"
cat >> kustomization.yaml <<EOT
patches:
  - target: { kind: Deployment, name: campus-app }
    patch: |-
      - op: add
        path: /spec/template/spec/containers/0/env/-
        value: { name: APP_VERSION, value: "$tag" }
EOT
kustomize build --load-restrictor LoadRestrictionsNone . > "$work/manifest.yaml"

echo "deploying $image"
kubectl apply -f "$work/manifest.yaml"
kubectl -n "$ns" annotate deployment/campus-app kubernetes.io/change-cause="deploy $tag by ${GITHUB_ACTOR:-$USER}" --overwrite
if ! kubectl -n "$ns" rollout status deployment/campus-app --timeout=300s; then
  echo "rollout of $tag failed: rolling back" >&2
  kubectl -n "$ns" rollout undo deployment/campus-app
  kubectl -n "$ns" rollout status deployment/campus-app --timeout=300s || true
  exit 1
fi
kubectl -n "$ns" rollout history deployment/campus-app | tail -5
"$here/ops/healthcheck.sh" http://127.0.0.1 --k8s
