#!/usr/bin/env bash
# Wrong answer for ckad-real-1/04-canary: v2 added with 2 replicas, v1 left at 10 (12 pods).
# Expected: the split check and the endpoint check fail.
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
        volumeMounts:
        - name: html
          mountPath: /usr/share/nginx/html
      volumes:
      - name: html
        configMap:
          name: frontend-v2
YAML
kubectl -n webfront rollout status deployment frontend-v2 --timeout=120s
