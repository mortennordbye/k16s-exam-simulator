#!/usr/bin/env bash
# Wrong answer for ckad-real-2/12-config-secret-volumes: the mounts are right (subPath form), but
# defaultMode is written as 400 in JSON, which is decimal 400 = octal 0620.
# Expected: checks 2 (secret volume fields) and 4 (file mode 400) fail; 1, 3 and 5 pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n configured patch deployment reporter --type=json -p '[
  {"op":"add","path":"/spec/template/spec/volumes","value":[
    {"name":"config","configMap":{"name":"reporter-config"}},
    {"name":"tls","secret":{"secretName":"reporter-tls","defaultMode":400}}]},
  {"op":"add","path":"/spec/template/spec/containers/0/volumeMounts","value":[
    {"name":"config","mountPath":"/etc/reporter"},
    {"name":"tls","mountPath":"/etc/tls/server.key","subPath":"tls.key","readOnly":true}]}]'
kubectl -n configured rollout status deployment reporter --timeout=120s
