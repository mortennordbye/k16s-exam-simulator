#!/usr/bin/env bash
# Wrong answer for ckad-real-1/11-secret-env: the Secret is written from a file made with echo
# (password ends with a newline), and DB_HOST keeps its plain value.
# Expected: the Secret check, the DB_HOST check and the running-pod check fail; the secretKeyRef check passes.
export KUBECONFIG=/etc/kubernetes/admin.conf
d=$(mktemp -d)
printf 'inventory_app' > "$d/username"
echo 'Inv3ntory-2026' > "$d/password"
kubectl -n inventory create secret generic db-credentials --from-file="$d/username" --from-file="$d/password"
rm -rf "$d"
kubectl -n inventory patch deployment db-client --type=json -p '[
  {"op":"replace","path":"/spec/template/spec/containers/0/env","value":[
    {"name":"DB_USER","valueFrom":{"secretKeyRef":{"name":"db-credentials","key":"username"}}},
    {"name":"DB_PASSWORD","valueFrom":{"secretKeyRef":{"name":"db-credentials","key":"password"}}},
    {"name":"DB_HOST","value":"postgres.inventory.svc.cluster.local"}]}]'
kubectl -n inventory rollout status deployment db-client --timeout=120s
