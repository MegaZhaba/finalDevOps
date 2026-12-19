#!/usr/bin/env bash
# Installs the cluster platform (idempotent, re-run safe), in dependency order:
#   1. External Secrets Operator      (secrets from SSM)
#   2. k8s/platform                    (ClusterSecretStore, Grafana secrets)
#   3. kube-prometheus-stack           (Prometheus, Alertmanager, Grafana)
#   4. Fluent Bit                      (logs -> CloudWatch)
# Runs on the k3s server: by hand or via the "platform" workflow (self-hosted runner).
set -euo pipefail

usage() { echo "usage: $0 [grafana-host]   (default: grafana.<this node's public ip>.nip.io)" >&2; exit 2; }
[[ "${1:-}" == -h ]] && usage
here="$(cd "$(dirname "$0")/.." && pwd)"
ESO_VERSION=2.15.0
KPS_VERSION=82.16.0
FLUENT_BIT_VERSION=0.59.1

for tool in helm kubectl curl; do command -v "$tool" > /dev/null || { echo "$tool not found" >&2; exit 1; }; done

if [[ -n "${1:-}" ]]; then
  grafana_host="$1"
else
  imds_token="$(curl -fsS -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')"
  public_ip="$(curl -fsS -H "X-aws-ec2-metadata-token: $imds_token" http://169.254.169.254/latest/meta-data/public-ipv4)"
  grafana_host="grafana.$public_ip.nip.io"
fi

echo "== 1/4 External Secrets Operator $ESO_VERSION"
helm upgrade --install external-secrets oci://ghcr.io/external-secrets/charts/external-secrets \
  --version "$ESO_VERSION" -n external-secrets --create-namespace \
  -f "$here/platform/external-secrets-values.yaml" --wait --timeout 5m

echo "== 2/4 ClusterSecretStore + Grafana secrets"
kubectl apply -k "$here/k8s/platform"
kubectl wait clustersecretstore/aws-ssm --for=condition=Ready --timeout=120s
kubectl -n monitoring wait externalsecret/grafana-secrets --for=condition=Ready --timeout=120s
# k3s's helm controller re-renders Traefik from the HelmChartConfig: wait for 2 ready replicas
for _ in $(seq 1 30); do
  [[ "$(kubectl -n kube-system get deploy traefik -o jsonpath='{.status.readyReplicas}' 2> /dev/null)" == 2 ]] && break
  sleep 10
done
kubectl -n kube-system rollout status deploy/traefik --timeout=120s

echo "== 3/4 kube-prometheus-stack $KPS_VERSION (Grafana: http://$grafana_host)"
helm upgrade --install kps oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
  --version "$KPS_VERSION" -n monitoring \
  -f "$here/platform/kube-prometheus-stack-values.yaml" \
  --set "grafana.ingress.hosts[0]=$grafana_host" --wait --timeout 10m

echo "== 4/4 Fluent Bit $FLUENT_BIT_VERSION -> CloudWatch Logs"
helm upgrade --install fluent-bit oci://ghcr.io/fluent/helm-charts/fluent-bit \
  --version "$FLUENT_BIT_VERSION" -n logging --create-namespace \
  -f "$here/platform/fluent-bit-values.yaml" --wait --timeout 5m

echo "platform ready. Grafana: http://$grafana_host (admin password: SSM /dv-islam-uzakov-3435/grafana/admin-password)"
