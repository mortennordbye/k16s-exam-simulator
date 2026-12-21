#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=portal
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
# Remove an earlier attempt.
kubectl -n $NS delete ingress --all --ignore-not-found >/dev/null
kubectl -n $NS delete deployment docs status fallback --ignore-not-found >/dev/null
kubectl -n $NS delete service docs status fallback --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l 'app in (docs,status,fallback)' --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
# Each app answers every path with its own page, so the Ingress decides which page a request gets.
for app in docs status fallback; do
  APP=$(tr '[:lower:]' '[:upper:]' <<< "$app")
  cat <<YAML | kubectl apply -f -
apiVersion: v1
kind: ConfigMap
metadata:
  name: $app-nginx
  namespace: portal
data:
  default.conf: |
    server {
      listen 80;
      location / {
        default_type text/plain;
        return 200 "$APP page of portal, path \$uri\n";
      }
    }
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $app
  namespace: portal
spec:
  replicas: 1
  selector:
    matchLabels: {app: $app}
  template:
    metadata:
      labels: {app: $app}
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
          name: $app-nginx
YAML
done
cat <<'YAML' | kubectl apply -f -
apiVersion: v1
kind: Service
metadata:
  name: docs
  namespace: portal
spec:
  selector: {app: docs}
  ports:
  - port: 80
    targetPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: status
  namespace: portal
spec:
  selector: {app: status}
  ports:
  - port: 8080
    targetPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: fallback
  namespace: portal
spec:
  selector: {app: fallback}
  ports:
  - port: 80
    targetPort: 80
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: portal
  namespace: portal
spec:
  ingressClassName: traefik
  rules:
  - host: docs.ckad.local
    http:
      paths:
      - path: /guide
        pathType: Exact
        backend:
          service:
            name: docs
            port:
              number: 80
YAML
echo "Environment ready: services docs, status, fallback and ingress portal in namespace portal"
