#!/usr/bin/env bash
# Wrong answer for ckad-real-2/09-startup-probe: the liveness probe gets initialDelaySeconds 70 and no
# startup probe is added. The pod then runs without restarts, but the task asked for a startup probe.
# Expected: checks 1 (startup probe), 2 (rollout with the startup probe) and 3 (liveness unchanged) fail; 4 passes.
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n slowstart patch deployment legacy-app --type=json -p '[
  {"op":"add","path":"/spec/template/spec/containers/0/livenessProbe/initialDelaySeconds","value":70}]'
kubectl -n slowstart rollout status deployment legacy-app --timeout=180s
