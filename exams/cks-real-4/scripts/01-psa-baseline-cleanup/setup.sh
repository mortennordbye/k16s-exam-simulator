#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=payments
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
for m in enforce warn audit enforce-version warn-version audit-version; do
  kubectl label namespace $NS pod-security.kubernetes.io/$m- >/dev/null 2>&1 || true
done
# Remove an earlier attempt, including its ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment checkout --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=checkout --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n $NS delete pod debug --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: checkout
  namespace: payments
spec:
  replicas: 2
  selector:
    matchLabels: {app: checkout}
  template:
    metadata:
      labels: {app: checkout}
    spec:
      hostPID: true
      containers:
      - name: checkout
        image: nginxinc/nginx-unprivileged:1.27-alpine
        ports:
        - containerPort: 8080
        securityContext:
          privileged: true
---
apiVersion: v1
kind: Pod
metadata:
  name: debug
  namespace: payments
  labels: {app: debug}
spec:
  containers:
  - name: debug
    image: busybox:1.37
    command: ["sleep", "infinity"]
    securityContext:
      privileged: true
YAML
echo "Environment ready: deployment checkout and pod debug in namespace payments"
