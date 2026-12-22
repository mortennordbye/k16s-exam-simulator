#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=batch-jobs
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt: all Jobs and their pods.
kubectl -n $NS delete job --all --ignore-not-found --wait=false >/dev/null
kubectl -n $NS delete pods --all --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
for _ in $(seq 60); do
  left=$(kubectl -n $NS get job -o name 2>/dev/null || true)
  [[ -z "$left" ]] && break
  sleep 0.5
done
echo "Environment ready: namespace batch-jobs exists, no Job in it"
