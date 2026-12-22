#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=locked
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
# Remove an earlier attempt, including its ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment edge --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=edge --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: edge
  namespace: locked
spec:
  replicas: 2
  selector:
    matchLabels: {app: edge}
  template:
    metadata:
      labels: {app: edge}
    spec:
      containers:
      - name: edge
        image: nginxinc/nginx-unprivileged:1.27-alpine
        ports:
        - containerPort: 8080
YAML
echo "Environment ready: deployment edge in namespace locked"
