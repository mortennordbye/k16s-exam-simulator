#!/usr/bin/env bash
# Reference solution for cks-real-3/08-psa-baseline
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl label namespace telemetry --overwrite \
  pod-security.kubernetes.io/enforce=baseline pod-security.kubernetes.io/enforce-version=v1.37 \
  pod-security.kubernetes.io/warn=restricted pod-security.kubernetes.io/warn-version=v1.37 \
  pod-security.kubernetes.io/audit=restricted pod-security.kubernetes.io/audit-version=v1.37
kubectl -n telemetry patch deployment node-agent --type=json -p '[
  {"op": "remove", "path": "/spec/template/spec/hostNetwork"},
  {"op": "remove", "path": "/spec/template/spec/hostPID"},
  {"op": "remove", "path": "/spec/template/spec/containers/0/securityContext"},
  {"op": "replace", "path": "/spec/template/spec/volumes/0", "value": {"name": "logs", "emptyDir": {}}}
]'
kubectl -n telemetry rollout status deployment node-agent --timeout=180s
kubectl -n telemetry delete pod debug-shell
kubectl -n telemetry get pods
