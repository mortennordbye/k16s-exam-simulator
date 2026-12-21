#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=webfront
STATE=/var/lib/k16s-ckad
mkdir -p $STATE
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment frontend-v1 frontend-v2 --ignore-not-found >/dev/null
kubectl -n $NS delete deployment -l app=frontend --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=frontend --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n $NS delete service frontend --ignore-not-found >/dev/null
cat <<'YAML' | kubectl apply -f - >/dev/null
apiVersion: v1
kind: ConfigMap
metadata:
  name: frontend-v1
  namespace: webfront
data:
  index.html: |
    v1
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: frontend-v2
  namespace: webfront
data:
  index.html: |
    v2
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: frontend-v1
  namespace: webfront
  labels: {app: frontend, version: v1}
spec:
  replicas: 10
  selector:
    matchLabels: {app: frontend, version: v1}
  template:
    metadata:
      labels: {app: frontend, version: v1}
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
        volumeMounts:
        - name: html
          mountPath: /usr/share/nginx/html
      volumes:
      - name: html
        configMap:
          name: frontend-v1
---
apiVersion: v1
kind: Service
metadata:
  name: frontend
  namespace: webfront
spec:
  selector: {app: frontend}
  ports:
  - port: 80
    targetPort: 80
YAML
# Keep the Service spec for the "do not change" check.
kubectl -n $NS get service frontend -o json | python3 -c '
import sys, json
s = json.load(sys.stdin)["spec"]
print(json.dumps({k: s.get(k) for k in ("selector", "ports", "type")}, sort_keys=True))' > $STATE/4-svc.json
echo "Environment ready: deployment frontend-v1 (10 replicas), service frontend and ConfigMaps frontend-v1, frontend-v2 in namespace webfront"
