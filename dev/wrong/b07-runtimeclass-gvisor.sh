#!/usr/bin/env bash
# Wrong answer for cks-bank/b07-runtimeclass-gvisor: dmesg runs on the node, not in a payments pod
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'YAML' | kubectl apply -f -
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata:
  name: gvisor
handler: runsc
YAML
kubectl -n sandbox patch deployment payments -p '{"spec":{"template":{"spec":{"runtimeClassName":"gvisor"}}}}'
kubectl -n sandbox rollout status deployment payments --timeout=90s
dmesg > /opt/cks-gvisor/dmesg.txt
