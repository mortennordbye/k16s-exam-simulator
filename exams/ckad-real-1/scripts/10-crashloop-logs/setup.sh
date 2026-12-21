#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=reports
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including its ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment report-api --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=report-api --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n $NS delete configmap app-config --ignore-not-found >/dev/null
rm -rf /opt/course/10
mkdir -p /opt/course/10
chown -R candidate:candidate /opt/course/10
cat <<'YAML' | kubectl apply -f - >/dev/null
apiVersion: v1
kind: ConfigMap
metadata:
  name: app-config
  namespace: reports
data:
  config.yaml: |
    report:
      format: pdf
      retentionDays: 30
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: report-api
  namespace: reports
spec:
  replicas: 1
  selector:
    matchLabels:
      app: report-api
  template:
    metadata:
      labels:
        app: report-api
    spec:
      terminationGracePeriodSeconds: 5
      containers:
      - name: app
        image: busybox:1.37
        command: ["sh", "-c"]
        args:
        - |
          echo "report-api 1.4.2 starting"
          if [ ! -f /etc/app/config.yaml ]; then
            echo "ERROR: cannot read config file /etc/app/config.yaml: no such file"
            exit 1
          fi
          echo "config loaded from /etc/app/config.yaml"
          exec sleep infinity
        volumeMounts:
        - name: config
          mountPath: /etc/config
      volumes:
      - name: config
        configMap:
          name: app-config
YAML
echo "Environment ready: deployment report-api in namespace reports"
