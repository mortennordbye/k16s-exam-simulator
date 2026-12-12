#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl create namespace shop --dry-run=client -o yaml | kubectl apply -f -
# Remove an earlier attempt, including its ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n shop delete deployment catalog --ignore-not-found >/dev/null
kubectl -n shop delete rs,pods -l app=catalog --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n shop create deployment catalog --image=nginxinc/nginx-unprivileged:1.27-alpine --replicas=2 --port=8080
echo "Environment ready: deployment catalog in namespace shop"
