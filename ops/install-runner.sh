#!/usr/bin/env bash
# Installs a self-hosted GitHub Actions runner on the k3s SERVER node.
# Why: AWS Academy Learner Lab cannot create the IAM role GitHub OIDC needs,
# so CD runs here and uses the node's instance role (LabInstanceProfile):
# no AWS keys in GitHub secrets at all.
#
# Run as root on the server (aws ssm start-session --target <server-id>):
#   sudo bash install-runner.sh https://github.com/<you>/dv-islam-uzakov-3435-campus-platform <registration-token>
# The token: repo Settings -> Actions -> Runners -> New self-hosted runner (valid 1 hour).
set -euo pipefail

usage() { echo "usage: $0 <repo-url> <registration-token>" >&2; exit 2; }
[[ $# -eq 2 ]] || usage
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }
repo_url="$1"
token="$2"
version="2.339.1"
user=runner
dir=/opt/actions-runner
labels="self-hosted,linux,x64,dv-islam-uzakov-3435"

id "$user" > /dev/null 2>&1 || useradd --create-home --shell /bin/bash "$user"
usermod -aG docker "$user" # build and push images

# kubectl access for the runner user (k3s writes a root-only kubeconfig)
install -d -o "$user" -g "$user" -m 0700 "/home/$user/.kube"
install -o "$user" -g "$user" -m 0600 /etc/rancher/k3s/k3s.yaml "/home/$user/.kube/config"

mkdir -p "$dir"
curl -sSL "https://github.com/actions/runner/releases/download/v$version/actions-runner-linux-x64-$version.tar.gz" | tar xz -C "$dir"
# k3s's kubectl reads /etc/rancher/k3s/k3s.yaml (root-only) unless KUBECONFIG is set;
# the runner service loads $dir/.env into every job.
grep -q '^KUBECONFIG=' "$dir/.env" 2> /dev/null || echo "KUBECONFIG=/home/$user/.kube/config" >> "$dir/.env"
chown -R "$user:$user" "$dir"
sudo -u "$user" "$dir/config.sh" --unattended --replace \
  --url "$repo_url" --token "$token" --name "$(hostname)-runner" --labels "$labels" --work _work
(cd "$dir" && ./svc.sh install "$user" && ./svc.sh start)
echo "runner installed with labels: $labels"
