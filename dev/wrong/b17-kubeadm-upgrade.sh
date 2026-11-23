#!/usr/bin/env bash
# Wrong answer for cks-bank/b17-kubeadm-upgrade: kubelet and kubectl are not put back on hold after the upgrade
export KUBECONFIG=/etc/kubernetes/admin.conf
ssh cilium-cp bash -s <<'REMOTE'
set -e
export KUBECONFIG=/etc/kubernetes/admin.conf
export DEBIAN_FRONTEND=noninteractive
sed -i 's#/core:/stable:/v1.36/#/core:/stable:/v1.37/#' /etc/apt/sources.list.d/kubernetes.list
apt-get update -q
V=$(apt-cache madison kubeadm | awk '{print $3}' | grep '^1\.37\.' | sort -V | tail -1)
echo "target package version: $V"
apt-mark unhold kubeadm
apt-get install -y -q --allow-change-held-packages kubeadm="$V"
apt-mark hold kubeadm
if [[ "$(kubectl version -o json | python3 -c 'import sys,json; print(json.load(sys.stdin)["serverVersion"]["gitVersion"])')" != "v${V%%-*}" ]]; then
  kubeadm upgrade apply -y "v${V%%-*}"
fi
kubectl drain cilium-cp --ignore-daemonsets --delete-emptydir-data --timeout=180s
apt-mark unhold kubelet kubectl
apt-get install -y -q kubelet="$V" kubectl="$V"
systemctl daemon-reload
systemctl restart kubelet
for i in $(seq 1 60); do kubectl get nodes >/dev/null 2>&1 && break; sleep 2; done
kubectl uncordon cilium-cp
kubectl wait --for=condition=Ready node/cilium-cp --timeout=180s
kubectl -n kube-system rollout status deploy/coredns --timeout=180s
kubectl get nodes > /opt/cks-upgrade/nodes.txt
cat /opt/cks-upgrade/nodes.txt
REMOTE
