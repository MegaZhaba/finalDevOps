#!/bin/bash
# shellcheck disable=SC2154  # lower-case values are filled in by Terraform templatefile()
# k3s AGENT bootstrap (private subnet, no public IP): EC2 user data
# rendered by Terraform templatefile(). Internet goes through the server (NAT).
# Log: /var/log/bootstrap.log
set -euo pipefail
exec > >(tee -a /var/log/bootstrap.log) 2>&1
echo "== bootstrap start $(date -u +%FT%TZ)"

PREFIX="${prefix}"
REGION="${region}"
K3S_VERSION="${k3s_version}"
SERVER_IP="${server_private_ip}"
TOKEN_PARAM="${token_param}"
ECR_PROVIDER_VERSION="v1.34.4"

retry() { # retry <attempts> <cmd...>
  local n=$1; shift
  for ((i = 1; i <= n; i++)); do "$@" && return 0; echo "retry $i/$n: $*"; sleep 10; done
  return 1
}

# --- 1. wait until the server's NAT works ---
retry 60 curl -sfo /dev/null https://get.k3s.io

# --- 2. packages + AWS CLI (instance role) ---
export DEBIAN_FRONTEND=noninteractive
retry 5 apt-get update -q
retry 5 apt-get install -y -q jq unzip curl
curl -sSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscli.zip
unzip -q /tmp/awscli.zip -d /tmp && /tmp/aws/install --update

# --- 3. ECR pulls with the instance role ---
mkdir -p /var/lib/rancher/credentialprovider/bin
curl -sSLf -o /var/lib/rancher/credentialprovider/bin/ecr-credential-provider \
  "https://artifacts.k8s.io/binaries/cloud-provider-aws/$ECR_PROVIDER_VERSION/linux/amd64/ecr-credential-provider-linux-amd64"
chmod 0755 /var/lib/rancher/credentialprovider/bin/ecr-credential-provider
cat > /var/lib/rancher/credentialprovider/config.yaml <<EOT
apiVersion: kubelet.config.k8s.io/v1
kind: CredentialProviderConfig
providers:
  - name: ecr-credential-provider
    matchImages: ["*.dkr.ecr.*.amazonaws.com"]
    defaultCacheDuration: "6h"
    apiVersion: credentialprovider.kubelet.k8s.io/v1
EOT

# --- 4. join token written by the server (wait until it is real) ---
token=""
for _ in $(seq 90); do
  token="$(aws ssm get-parameter --region "$REGION" --name "$TOKEN_PARAM" --with-decryption --query Parameter.Value --output text || true)"
  [[ -n "$token" && "$token" != PLACEHOLDER* ]] && break
  echo "waiting for the k3s token..."; sleep 10
done
[[ "$token" != PLACEHOLDER* ]] || { echo "no k3s token in $TOKEN_PARAM"; exit 1; }

# --- 5. k3s agent, labelled for the database ---
# Kubelet memory reservation: the nodes have no swap, so without it a node that
# receives evicted pods (drain drill) runs out of memory and hangs (the agent did:
# NotReady, reboot needed). Reserved memory is kept out of "allocatable", and the
# kubelet evicts pods before the kernel thrashes.
curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION="$K3S_VERSION" K3S_URL="https://$SERVER_IP:6443" K3S_TOKEN="$token" \
  sh -s - agent --node-name "$PREFIX-agent" --node-label role=db \
  --kubelet-arg=system-reserved=memory=256Mi \
  --kubelet-arg=kube-reserved=memory=256Mi \
  --kubelet-arg='eviction-hard=memory.available<150Mi'
echo "== bootstrap done $(date -u +%FT%TZ)"
