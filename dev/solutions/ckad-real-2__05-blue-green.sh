#!/usr/bin/env bash
# Reference solution for ckad-real-2/05-blue-green
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: shop-green
  namespace: bluegreen
  labels: {app: shop, color: green}
spec:
  replicas: 3
  selector:
    matchLabels: {app: shop, color: green}
  template:
    metadata:
      labels: {app: shop, color: green}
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
          name: shop-green
YAML
kubectl -n bluegreen rollout status deployment shop-green --timeout=120s
kubectl -n bluegreen patch service shop -p '{"spec":{"selector":{"app":"shop","color":"green"}}}'
kubectl -n bluegreen scale deployment shop-blue --replicas=0
# Wait until the blue pods are gone.
for _ in $(seq 60); do
  n=$(kubectl -n bluegreen get pods -l app=shop,color=blue --no-headers 2>/dev/null | wc -l)
  [[ $n -eq 0 ]] && break
  sleep 2
done
kubectl -n bluegreen get pods -l app=shop -L color
