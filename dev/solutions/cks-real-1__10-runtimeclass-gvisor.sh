#!/usr/bin/env bash
# Reference solution for cks-real-1/10-runtimeclass-gvisor
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'Y' | kubectl apply -f -
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata:
  name: gvisor
handler: runsc
Y
kubectl -n sandbox patch deployment payments -p '{"spec":{"template":{"spec":{"runtimeClassName":"gvisor"}}}}'
kubectl -n sandbox rollout status deployment payments --timeout=180s
mkdir -p /opt/cks-gvisor
kubectl -n sandbox exec deploy/payments -- dmesg > /opt/cks-gvisor/dmesg.txt
cat /opt/cks-gvisor/dmesg.txt
