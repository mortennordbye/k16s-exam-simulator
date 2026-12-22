#!/usr/bin/env bash
# Reference solution for ckad-real-2/12-config-secret-volumes
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n configured patch deployment reporter --type=json -p '[
  {"op":"add","path":"/spec/template/spec/volumes","value":[
    {"name":"config","configMap":{"name":"reporter-config"}},
    {"name":"tls","secret":{"secretName":"reporter-tls","defaultMode":256,
      "items":[{"key":"tls.key","path":"server.key"}]}}]},
  {"op":"add","path":"/spec/template/spec/containers/0/volumeMounts","value":[
    {"name":"config","mountPath":"/etc/reporter"},
    {"name":"tls","mountPath":"/etc/tls","readOnly":true}]}]'
kubectl -n configured rollout status deployment reporter --timeout=120s
