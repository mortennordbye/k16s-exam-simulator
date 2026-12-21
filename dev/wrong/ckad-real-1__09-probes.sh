#!/usr/bin/env bash
# Wrong answer for ckad-real-1/09-probes: readiness path and port fixed but periodSeconds stays 10,
# and the liveness probe is an httpGet, not a TCP check.
# Expected: the readiness and liveness checks fail; rollout and endpoint checks pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n health patch deployment status-page --type=json -p '[
  {"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe",
   "value":{"httpGet":{"path":"/healthz","port":80},"periodSeconds":10}},
  {"op":"add","path":"/spec/template/spec/containers/0/livenessProbe",
   "value":{"httpGet":{"path":"/healthz","port":80},"initialDelaySeconds":10}}]'
kubectl -n health rollout status deployment status-page --timeout=120s
