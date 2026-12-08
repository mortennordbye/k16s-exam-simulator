#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/lib.sh"

log_step "kubeadm / kubelet / kubectl"

already_done "kubeadm" && { log_skip "kubeadm"; exit 0; }

# v1.31 repo uses PGP v3 keys rejected by Debian 13's sqv verifier; use ≥1.32
K8S_VERSION="${K16S_K8S_VERSION:-1.33}"

apt_install curl ca-certificates gnupg2 apt-transport-https

curl -fsSL "https://pkgs.k8s.io/core:/stable:/v${K8S_VERSION}/deb/Release.key" \
  | gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
chmod a+r /etc/apt/keyrings/kubernetes-apt-keyring.gpg

echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] \
https://pkgs.k8s.io/core:/stable:/v${K8S_VERSION}/deb/ /" \
  > /etc/apt/sources.list.d/kubernetes.list

apt-get update -q
# kubeadm >= 1.37 no longer depends on cri-tools, so install crictl by name
apt_install kubeadm kubelet kubectl cri-tools
log_ok "Installed kubeadm, kubelet, kubectl, crictl (v${K8S_VERSION}.x)"

cat > /etc/crictl.yaml <<'CRICTL'
runtime-endpoint: unix:///run/containerd/containerd.sock
image-endpoint: unix:///run/containerd/containerd.sock
timeout: 10
CRICTL
log_ok "crictl points at containerd"

apt-mark hold kubelet kubeadm kubectl
log_ok "Packages held at current version"

systemctl enable kubelet
log_ok "kubelet enabled"

mark_done "kubeadm"
