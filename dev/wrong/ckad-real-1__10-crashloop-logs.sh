#!/usr/bin/env bash
# Wrong answer for ckad-real-1/10-crashloop-logs: the whole log goes to error.txt (two lines), and the
# ConfigMap is mounted at /etc/app/config.yaml without subPath (a directory, so the pod still crashes).
# Expected: the error.txt check and the running-pod check fail; both guards pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
printf '%s\n' 'report-api 1.4.2 starting' 'ERROR: cannot read config file /etc/app/config.yaml: no such file' > /opt/course/10/error.txt
kubectl -n reports patch deployment report-api --type=json -p '[
  {"op":"replace","path":"/spec/template/spec/containers/0/volumeMounts/0/mountPath","value":"/etc/app/config.yaml"}]'
kubectl -n reports rollout status deployment report-api --timeout=40s || true
