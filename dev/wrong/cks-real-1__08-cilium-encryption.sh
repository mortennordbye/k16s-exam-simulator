#!/usr/bin/env bash
# Wrong answer for cks-real-1/08-cilium-encryption: saves the encrypt status before encryption is on (file shows Disabled)
export KUBECONFIG=/etc/kubernetes/admin.conf
ssh cilium-cp bash -s <<'EOS'
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-cilium
kubectl -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg encrypt status > /opt/cks-cilium/encrypt-status.txt
V=$(kubectl -n kube-system get ds cilium -o jsonpath='{.spec.template.spec.containers[0].image}' | sed -E 's/.*:v([0-9.]+).*/\1/')
cilium upgrade --version "$V" --reuse-values --set encryption.enabled=true --set encryption.type=wireguard
kubectl -n kube-system rollout restart ds/cilium
kubectl -n kube-system rollout status ds/cilium --timeout=180s
EOS
