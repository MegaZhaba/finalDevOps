#!/bin/bash
# shellcheck disable=SC2154  # lower-case values are filled in by Terraform templatefile()
# k3s SERVER bootstrap: EC2 user data rendered by Terraform templatefile().
# Runs once on first boot. Everything it sets up also survives reboots
# (systemd units), because Learner Lab stops instances between sessions.
# Log: /var/log/bootstrap.log
set -euo pipefail
exec > >(tee -a /var/log/bootstrap.log) 2>&1
echo "== bootstrap start $(date -u +%FT%TZ)"

PREFIX="${prefix}"
REGION="${region}"
K3S_VERSION="${k3s_version}"
VPC_CIDR="${vpc_cidr}"
PRIVATE_CIDR="${private_subnet_cidr}"
TOKEN_PARAM="${token_param}"
ECR_PROVIDER_VERSION="v1.34.4"

retry() { # retry <attempts> <cmd...>
  local n=$1; shift
  for ((i = 1; i <= n; i++)); do "$@" && return 0; echo "retry $i/$n: $*"; sleep 10; done
  return 1
}

# --- 1. NAT instance for the private subnet (instead of a paid NAT Gateway) ---
echo "net.ipv4.ip_forward = 1" > /etc/sysctl.d/99-nat.conf
sysctl --system > /dev/null
IFACE="$(ip route show default | awk '{print $5; exit}')"
cat > /usr/local/sbin/nat-masquerade.sh <<EOT
#!/bin/bash
# Re-applied by a timer: docker and k3s rewrite iptables on restart.
set -euo pipefail
iptables -t nat -C POSTROUTING -s $PRIVATE_CIDR ! -d $VPC_CIDR -o $IFACE -j MASQUERADE 2>/dev/null \
  || iptables -t nat -A POSTROUTING -s $PRIVATE_CIDR ! -d $VPC_CIDR -o $IFACE -j MASQUERADE
iptables -C FORWARD -s $PRIVATE_CIDR -j ACCEPT 2>/dev/null || iptables -I FORWARD -s $PRIVATE_CIDR -j ACCEPT
iptables -C FORWARD -d $PRIVATE_CIDR -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null \
  || iptables -I FORWARD -d $PRIVATE_CIDR -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
EOT
chmod 0755 /usr/local/sbin/nat-masquerade.sh
cat > /etc/systemd/system/nat-masquerade.service <<EOT
[Unit]
Description=NAT (masquerade) for the private subnet
After=network-online.target docker.service k3s.service
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/nat-masquerade.sh
EOT
cat > /etc/systemd/system/nat-masquerade.timer <<EOT
[Unit]
Description=Re-apply NAT rules
[Timer]
OnBootSec=30s
OnUnitActiveSec=2min
[Install]
WantedBy=timers.target
EOT
systemctl daemon-reload
systemctl start nat-masquerade.service
systemctl enable --now nat-masquerade.timer

# --- 2. packages: AWS CLI (uses the instance role), docker for the CI runner ---
export DEBIAN_FRONTEND=noninteractive
retry 5 apt-get update -q
retry 5 apt-get install -y -q jq unzip curl docker.io
systemctl enable --now docker
systemctl start nat-masquerade.service # docker just set FORWARD policy to DROP
curl -sSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscli.zip
unzip -q /tmp/awscli.zip -d /tmp && /tmp/aws/install --update

# --- 3. ECR pulls with the instance role (no imagePullSecrets, no keys) ---
# k3s picks this up automatically from /var/lib/rancher/credentialprovider.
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

# --- 4. k3s server ---
# Kubelet memory reservation: the nodes have no swap, so without it a node that
# receives evicted pods (drain drill) runs out of memory and hangs (the agent did:
# NotReady, reboot needed). Reserved memory is kept out of "allocatable", and the
# kubelet evicts pods before the kernel thrashes.
curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION="$K3S_VERSION" sh -s - server \
  --node-name "$PREFIX-server" \
  --node-label role=server \
  --kubelet-arg=system-reserved=memory=256Mi \
  --kubelet-arg=kube-reserved=memory=256Mi \
  --kubelet-arg='eviction-hard=memory.available<150Mi' \
  --write-kubeconfig-mode 0600
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
retry 30 kubectl wait --for=condition=Ready "node/$PREFIX-server" --timeout=10s

# --- 5. publish the join token for the agent (SSM SecureString, not user data) ---
retry 10 aws ssm put-parameter --region "$REGION" --name "$TOKEN_PARAM" --type SecureString --overwrite \
  --value "$(cat /var/lib/rancher/k3s/server/node-token)" > /dev/null

# --- 6. tools for deploys from this node (CI runner): helm, kustomize ---
curl -sSL https://get.helm.sh/helm-v3.22.2-linux-amd64.tar.gz | tar xz -C /tmp && install /tmp/linux-amd64/helm /usr/local/bin/helm
curl -sSL "https://github.com/kubernetes-sigs/kustomize/releases/download/kustomize%2Fv5.5.0/kustomize_v5.5.0_linux_amd64.tar.gz" | tar xz -C /usr/local/bin kustomize

systemctl start nat-masquerade.service
echo "== bootstrap done $(date -u +%FT%TZ)"
