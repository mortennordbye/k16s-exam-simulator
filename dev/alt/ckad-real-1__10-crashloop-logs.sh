#!/usr/bin/env bash
# Other right answer for ckad-real-1/10-crashloop-logs: mount only the key with subPath at the file path.
# Expected: all checks pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
echo 'ERROR: cannot read config file /etc/app/config.yaml: no such file' > /opt/course/10/error.txt
kubectl -n reports patch deployment report-api --type=json -p '[
  {"op":"replace","path":"/spec/template/spec/containers/0/volumeMounts/0",
   "value":{"name":"config","mountPath":"/etc/app/config.yaml","subPath":"config.yaml"}}]'
kubectl -n reports rollout status deployment report-api --timeout=120s
