#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=health
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including its ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment status-page --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=status-page --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
cat <<'YAML' | kubectl apply -f - >/dev/null
apiVersion: v1
kind: ConfigMap
metadata:
  name: status-page-files
  namespace: health
data:
  healthz: "ok\n"
---
apiVersion: v1
kind: Service
metadata:
  name: status-page
  namespace: health
spec:
  selector:
    app: status-page
  ports:
  - port: 80
    targetPort: http
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: status-page
  namespace: health
spec:
  replicas: 2
  selector:
    matchLabels:
      app: status-page
  template:
    metadata:
      labels:
        app: status-page
    spec:
      containers:
      - name: web
        image: nginx:1.27-alpine
        ports:
        - name: http
          containerPort: 80
        readinessProbe:
          httpGet:
            path: /health
            port: 8080
          periodSeconds: 10
        volumeMounts:
        - name: files
          mountPath: /usr/share/nginx/html/healthz
          subPath: healthz
      volumes:
      - name: files
        configMap:
          name: status-page-files
YAML
echo "Environment ready: deployment status-page and service status-page in namespace health"
