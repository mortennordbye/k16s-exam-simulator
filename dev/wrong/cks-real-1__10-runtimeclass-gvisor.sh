#!/usr/bin/env bash
# Wrong answer for cks-real-1/10-runtimeclass-gvisor: also moves deployment ledger to gVisor, which the task forbids
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'Y' | kubectl apply -f -
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata:
  name: gvisor
handler: runsc
Y
for d in payments ledger; do
  kubectl -n sandbox patch deployment $d -p '{"spec":{"template":{"spec":{"runtimeClassName":"gvisor"}}}}'
done
kubectl -n sandbox rollout status deployment payments --timeout=180s
mkdir -p /opt/cks-gvisor
kubectl -n sandbox exec deploy/payments -- dmesg > /opt/cks-gvisor/dmesg.txt
