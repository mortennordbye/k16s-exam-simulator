#!/usr/bin/env bash
# Reference solution for ckad-real-1/11-secret-env
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n inventory create secret generic db-credentials \
  --from-literal=username=inventory_app --from-literal=password=Inv3ntory-2026
kubectl -n inventory patch deployment db-client --type=json -p '[
  {"op":"replace","path":"/spec/template/spec/containers/0/env","value":[
    {"name":"DB_USER","valueFrom":{"secretKeyRef":{"name":"db-credentials","key":"username"}}},
    {"name":"DB_PASSWORD","valueFrom":{"secretKeyRef":{"name":"db-credentials","key":"password"}}},
    {"name":"DB_HOST","valueFrom":{"configMapKeyRef":{"name":"db-config","key":"host"}}}]}]'
kubectl -n inventory rollout status deployment db-client --timeout=120s
