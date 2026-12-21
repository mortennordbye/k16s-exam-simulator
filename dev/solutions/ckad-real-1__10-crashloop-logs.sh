#!/usr/bin/env bash
# Reference solution for ckad-real-1/10-crashloop-logs
export KUBECONFIG=/etc/kubernetes/admin.conf
# The container may not have crashed yet right after setup: wait for a log with the error.
for _ in $(seq 1 60); do
  LINE=$(kubectl -n reports logs deploy/report-api --previous 2>/dev/null | grep ERROR || kubectl -n reports logs deploy/report-api 2>/dev/null | grep ERROR || true)
  [[ -n "$LINE" ]] && break
  sleep 2
done
echo "$LINE" > /opt/course/10/error.txt
kubectl -n reports patch deployment report-api --type=json -p '[
  {"op":"replace","path":"/spec/template/spec/containers/0/volumeMounts/0/mountPath","value":"/etc/app"}]'
kubectl -n reports rollout status deployment report-api --timeout=120s
