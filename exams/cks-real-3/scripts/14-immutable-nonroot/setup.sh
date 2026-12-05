#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl create namespace checkout --dry-run=client -o yaml | kubectl apply -f -
kubectl -n checkout delete deployment cart-api --ignore-not-found >/dev/null
cat <<'EOF' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: cart-api
  namespace: checkout
spec:
  replicas: 2
  selector:
    matchLabels: {app: cart-api}
  template:
    metadata:
      labels: {app: cart-api}
    spec:
      containers:
      - name: api
        image: nginxinc/nginx-unprivileged:1.27-alpine
        ports:
        - containerPort: 8080
EOF
echo "Environment ready: deployment cart-api in namespace checkout"
