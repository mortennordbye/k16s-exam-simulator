#!/usr/bin/env bash
# Reference solution for ckad-real-1/12-security-context
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n hardening patch deployment sec-app --type=json -p '[
  {"op":"add","path":"/spec/template/spec/securityContext","value":{"runAsUser":1000,"runAsGroup":3000}},
  {"op":"add","path":"/spec/template/spec/containers/0/securityContext",
   "value":{"allowPrivilegeEscalation":false,"capabilities":{"add":["NET_ADMIN","SYS_TIME"]}}}]'
kubectl -n hardening rollout status deployment sec-app --timeout=120s
