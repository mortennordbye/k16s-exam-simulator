#!/usr/bin/env bash
# Wrong answer for ckad-real-2/16-ingress-two-hosts: /guide and the default backend are right, but the status
# rule is added with "kubectl create ingress"-style pathType Exact, so only / matches and /health gets the
# fallback page. Expected: 2, 5 (status rule pathType; status.ckad.local/health). 1, 3, 4, 6, 7 pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n portal wait --for=condition=Available deployment/docs deployment/status deployment/fallback --timeout=120s
kubectl -n portal patch ingress portal --type=json -p '[
  {"op":"replace","path":"/spec/rules/0/http/paths/0/pathType","value":"Prefix"},
  {"op":"add","path":"/spec/defaultBackend","value":{"service":{"name":"fallback","port":{"number":80}}}},
  {"op":"add","path":"/spec/rules/-","value":{"host":"status.ckad.local","http":{"paths":[
    {"path":"/","pathType":"Exact","backend":{"service":{"name":"status","port":{"number":8080}}}}]}}}]'
sleep 5
