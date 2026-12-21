#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=inventory
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including its ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment db-client --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=db-client --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n $NS delete secret db-credentials --ignore-not-found >/dev/null
kubectl -n $NS delete configmap db-config --ignore-not-found >/dev/null
cat <<'YAML' | kubectl apply -f - >/dev/null
apiVersion: v1
kind: ConfigMap
metadata:
  name: db-config
  namespace: inventory
data:
  host: postgres.inventory.svc.cluster.local
  port: "5432"
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: db-client
  namespace: inventory
spec:
  replicas: 1
  selector:
    matchLabels:
      app: db-client
  template:
    metadata:
      labels:
        app: db-client
    spec:
      terminationGracePeriodSeconds: 5
      containers:
      - name: client
        image: busybox:1.37
        command: ["sleep", "infinity"]
        env:
        - name: DB_USER
          value: inventory_app
        - name: DB_PASSWORD
          value: Inv3ntory-2026
        - name: DB_HOST
          value: postgres.inventory.svc.cluster.local
YAML
echo "Environment ready: deployment db-client and configmap db-config in namespace inventory"
