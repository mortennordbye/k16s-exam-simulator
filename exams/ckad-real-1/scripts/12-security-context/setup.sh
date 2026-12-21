#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=hardening
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including its ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment sec-app --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=sec-app --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
cat <<'YAML' | kubectl apply -f - >/dev/null
apiVersion: apps/v1
kind: Deployment
metadata:
  name: sec-app
  namespace: hardening
spec:
  replicas: 1
  selector:
    matchLabels:
      app: sec-app
  template:
    metadata:
      labels:
        app: sec-app
    spec:
      terminationGracePeriodSeconds: 5
      containers:
      - name: app
        image: busybox:1.37
        command: ["sleep", "infinity"]
      - name: log-agent
        image: busybox:1.37
        command: ["sleep", "infinity"]
YAML
echo "Environment ready: deployment sec-app in namespace hardening"
