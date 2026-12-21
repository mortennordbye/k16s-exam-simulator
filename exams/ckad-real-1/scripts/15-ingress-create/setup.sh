#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=storefront
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
# Remove an earlier attempt.
kubectl -n $NS delete ingress --all --ignore-not-found >/dev/null
kubectl -n $NS delete deployment shop api --ignore-not-found >/dev/null
kubectl -n $NS delete service shop api --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l 'app in (shop,api)' --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
# Each app answers every path with its own page, so the Ingress decides which page a path gets.
cat <<'YAML' | kubectl apply -f -
apiVersion: v1
kind: ConfigMap
metadata:
  name: shop-nginx
  namespace: storefront
data:
  default.conf: |
    server {
      listen 80;
      location / {
        default_type text/plain;
        return 200 "SHOP front page: storefront web shop\n";
      }
    }
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: api-nginx
  namespace: storefront
data:
  default.conf: |
    server {
      listen 80;
      location / {
        default_type application/json;
        return 200 "{\"service\": \"storefront-api\", \"path\": \"$uri\"}\n";
      }
    }
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: shop
  namespace: storefront
spec:
  replicas: 1
  selector:
    matchLabels: {app: shop}
  template:
    metadata:
      labels: {app: shop}
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
        volumeMounts:
        - name: conf
          mountPath: /etc/nginx/conf.d
      volumes:
      - name: conf
        configMap:
          name: shop-nginx
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api
  namespace: storefront
spec:
  replicas: 1
  selector:
    matchLabels: {app: api}
  template:
    metadata:
      labels: {app: api}
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
        volumeMounts:
        - name: conf
          mountPath: /etc/nginx/conf.d
      volumes:
      - name: conf
        configMap:
          name: api-nginx
---
apiVersion: v1
kind: Service
metadata:
  name: shop
  namespace: storefront
spec:
  selector: {app: shop}
  ports:
  - port: 80
    targetPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: api
  namespace: storefront
spec:
  selector: {app: api}
  ports:
  - port: 8080
    targetPort: 80
YAML
echo "Environment ready: deployments and services shop and api in namespace storefront"
