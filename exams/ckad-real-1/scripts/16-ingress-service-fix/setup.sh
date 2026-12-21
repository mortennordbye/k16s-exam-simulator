#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=catalog-web
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
# Remove an earlier attempt (also frees nodePort 30081).
kubectl -n $NS delete ingress --all --ignore-not-found >/dev/null
kubectl -n $NS delete service --all --ignore-not-found >/dev/null
kubectl -n $NS delete deployment catalog --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=catalog --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
cat <<'YAML' | kubectl apply -f -
apiVersion: v1
kind: ConfigMap
metadata:
  name: catalog-nginx
  namespace: catalog-web
data:
  default.conf: |
    server {
      listen 80;
      location / {
        default_type text/plain;
        return 200 "CATALOG page: 42 products\n";
      }
    }
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: catalog
  namespace: catalog-web
spec:
  replicas: 2
  selector:
    matchLabels: {app: catalog}
  template:
    metadata:
      labels: {app: catalog, tier: web}
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
        ports:
        - name: http
          containerPort: 80
        volumeMounts:
        - name: conf
          mountPath: /etc/nginx/conf.d
      volumes:
      - name: conf
        configMap:
          name: catalog-nginx
---
apiVersion: v1
kind: Service
metadata:
  name: catalog-svc
  namespace: catalog-web
spec:
  selector: {app: catalogue}
  ports:
  - port: 80
    targetPort: 8080
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: catalog
  namespace: catalog-web
spec:
  ingressClassName: traefik
  rules:
  - host: catalog.ckad.local
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: catalog-service
            port:
              number: 80
YAML
# Saved for the guard check: the Deployment must not change.
mkdir -p /var/lib/k16s-ckad
kubectl -n $NS get deployment catalog -o json | python3 -c '
import sys, json, hashlib
s = json.load(sys.stdin)["spec"]
m = s["template"]["metadata"]
(m.get("annotations") or {}).pop("kubectl.kubernetes.io/restartedAt", None)
if not m.get("annotations"):
    m.pop("annotations", None)
print(hashlib.sha256(json.dumps([s["replicas"], s["selector"], s["template"]], sort_keys=True).encode()).hexdigest())' \
  > /var/lib/k16s-ckad/16-deployment.sha256
echo "Environment ready: deployment catalog, service catalog-svc and ingress catalog in namespace catalog-web"
