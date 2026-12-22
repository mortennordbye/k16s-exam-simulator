#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=bluegreen
STATE=/var/lib/k16s-ckad
mkdir -p $STATE
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment shop-blue shop-green --ignore-not-found >/dev/null
kubectl -n $NS delete deployment -l app=shop --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=shop --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n $NS delete service shop --ignore-not-found >/dev/null
cat <<'YAML' | kubectl apply -f - >/dev/null
apiVersion: v1
kind: ConfigMap
metadata:
  name: shop-blue
  namespace: bluegreen
data:
  index.html: |
    blue
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: shop-green
  namespace: bluegreen
data:
  index.html: |
    green
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: shop-blue
  namespace: bluegreen
  labels: {app: shop, color: blue}
spec:
  replicas: 3
  selector:
    matchLabels: {app: shop, color: blue}
  template:
    metadata:
      labels: {app: shop, color: blue}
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
          name: shop-blue
---
apiVersion: v1
kind: Service
metadata:
  name: shop
  namespace: bluegreen
spec:
  selector: {app: shop, color: blue}
  ports:
  - port: 80
    targetPort: 80
YAML
# Keep the UIDs for the "do not delete" checks.
{
  kubectl -n $NS get deployment shop-blue -o jsonpath='{.metadata.uid}'; echo
  kubectl -n $NS get service shop -o jsonpath='{.metadata.uid}'; echo
} > $STATE/m2-5-uids.tmp
mv $STATE/m2-5-uids.tmp $STATE/m2-5-uids
echo "Environment ready: deployment shop-blue (3 replicas), service shop and ConfigMaps shop-blue, shop-green in namespace bluegreen"
