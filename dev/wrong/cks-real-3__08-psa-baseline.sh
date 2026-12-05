#!/usr/bin/env bash
# Wrong answer for cks-real-3/08-psa-baseline: no version labels, removes only privileged and the host namespaces
# (hostPath stays, so the new pods are rejected and the old ones keep running), and deletes every bare pod
# that the restricted warning lists (log-shipper too)
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl label namespace telemetry --overwrite \
  pod-security.kubernetes.io/enforce=baseline pod-security.kubernetes.io/warn=restricted pod-security.kubernetes.io/audit=restricted
kubectl -n telemetry patch deployment node-agent --type=json -p '[
  {"op": "remove", "path": "/spec/template/spec/hostNetwork"},
  {"op": "remove", "path": "/spec/template/spec/hostPID"},
  {"op": "remove", "path": "/spec/template/spec/containers/0/securityContext"}
]'
kubectl -n telemetry rollout status deployment node-agent --timeout=30s
kubectl -n telemetry delete pod debug-shell log-shipper
