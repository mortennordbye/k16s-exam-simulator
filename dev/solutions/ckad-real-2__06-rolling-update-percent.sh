#!/usr/bin/env bash
# Reference solution for ckad-real-2/06-rolling-update-percent
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n rolling patch deployment api --type=json -p '[
  {"op": "replace", "path": "/spec/strategy", "value": {"type": "RollingUpdate", "rollingUpdate": {"maxSurge": "50%", "maxUnavailable": "25%"}}},
  {"op": "replace", "path": "/spec/template/spec/containers/0/name", "value": "web"},
  {"op": "replace", "path": "/spec/template/spec/containers/0/image", "value": "nginx:1.27-alpine"}
]'
kubectl -n rolling rollout status deployment api --timeout=180s
# Wait until the old pods are gone.
for _ in $(seq 60); do
  n=$(kubectl -n rolling get pods -l app=api --no-headers 2>/dev/null | wc -l)
  [[ $n -eq 4 ]] && break
  sleep 2
done
kubectl -n rolling rollout history deployment api
