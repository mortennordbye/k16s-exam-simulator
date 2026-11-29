#!/usr/bin/env bash
# Wrong answer for cks-bank/b19-cilium-encryption: encrypt status is saved before the agent restarts, so the file shows encryption off
export KUBECONFIG=/etc/kubernetes/admin.conf
ssh cilium-cp bash -s <<'REMOTE'
export KUBECONFIG=/etc/kubernetes/admin.conf
V=$(kubectl -n kube-system get ds cilium -o jsonpath='{.spec.template.spec.containers[0].image}' | sed -E 's/.*:v([0-9.]+).*/\1/')
kubectl -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg encrypt status > /opt/cks-cilium/encrypt-status.txt
cilium upgrade --version "$V" --reuse-values --set encryption.enabled=true --set encryption.type=wireguard
kubectl -n kube-system rollout restart ds/cilium
kubectl -n kube-system rollout status ds/cilium --timeout=180s
cat /opt/cks-cilium/encrypt-status.txt
REMOTE
