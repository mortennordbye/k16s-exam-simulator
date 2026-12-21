#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=slowstart
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including its ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment legacy-app --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=legacy-app --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
# The application needs about 60 seconds before /tmp/healthy exists. The liveness probe
# kills it after about 15 seconds, so the pod restarts again and again.
cat <<'YAML' | kubectl apply -f - >/dev/null
apiVersion: apps/v1
kind: Deployment
metadata:
  name: legacy-app
  namespace: slowstart
spec:
  replicas: 1
  selector:
    matchLabels:
      app: legacy-app
  template:
    metadata:
      labels:
        app: legacy-app
    spec:
      terminationGracePeriodSeconds: 5
      containers:
      - name: app
        image: busybox:1.37
        command: ["sh", "-c"]
        args:
        - |
          echo "legacy-app: loading data, this takes about 60 seconds"
          sleep 60
          touch /tmp/healthy
          echo "legacy-app: ready"
          exec sleep infinity
        livenessProbe:
          exec:
            command: ["cat", "/tmp/healthy"]
          periodSeconds: 5
          failureThreshold: 3
YAML
echo "Environment ready: deployment legacy-app in namespace slowstart"
