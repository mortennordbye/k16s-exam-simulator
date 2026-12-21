#!/usr/bin/env bash
# Reference solution for ckad-real-1/04-canary
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: frontend-v2
  namespace: webfront
  labels: {app: frontend, version: v2}
spec:
  replicas: 2
  selector:
    matchLabels: {app: frontend, version: v2}
  template:
    metadata:
      labels: {app: frontend, version: v2}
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
          name: frontend-v2
YAML
kubectl -n webfront scale deployment frontend-v1 --replicas=8
kubectl -n webfront rollout status deployment frontend-v1 --timeout=120s
kubectl -n webfront rollout status deployment frontend-v2 --timeout=120s
# Wait until the scaled-down pods are gone.
for _ in $(seq 60); do
  n=$(kubectl -n webfront get pods -l app=frontend --no-headers 2>/dev/null | grep -vc Terminating || true)
  t=$(kubectl -n webfront get pods -l app=frontend --no-headers 2>/dev/null | wc -l)
  [[ $n -eq 10 && $t -eq 10 ]] && break
  sleep 2
done
kubectl -n webfront get pods -l app=frontend -L version
