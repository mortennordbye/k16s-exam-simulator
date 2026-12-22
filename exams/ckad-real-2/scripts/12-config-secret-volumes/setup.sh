#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=configured
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including its ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment reporter --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=reporter --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n $NS delete configmap reporter-config --ignore-not-found >/dev/null
kubectl -n $NS delete secret reporter-tls --ignore-not-found >/dev/null
cat <<'YAML' | kubectl apply -f - >/dev/null
apiVersion: v1
kind: ConfigMap
metadata:
  name: reporter-config
  namespace: configured
data:
  app.properties: |
    report.interval=60
    report.format=json
    report.target=https://reports.example.internal
  log.level: info
---
apiVersion: v1
kind: Secret
metadata:
  name: reporter-tls
  namespace: configured
type: Opaque
stringData:
  tls.crt: |
    -----BEGIN CERTIFICATE-----
    reporter-dummy-certificate
    -----END CERTIFICATE-----
  tls.key: |
    -----BEGIN PRIVATE KEY-----
    reporter-dummy-key
    -----END PRIVATE KEY-----
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: reporter
  namespace: configured
spec:
  replicas: 1
  selector:
    matchLabels:
      app: reporter
  template:
    metadata:
      labels:
        app: reporter
    spec:
      terminationGracePeriodSeconds: 5
      containers:
      - name: reporter
        image: busybox:1.37
        command: ["sh", "-c", "echo reporter started; sleep infinity"]
YAML
echo "Environment ready: deployment reporter, configmap reporter-config and secret reporter-tls in namespace configured"
