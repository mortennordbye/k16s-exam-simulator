#!/usr/bin/env bash
# Wrong answer for ckad-real-2/05-blue-green: "kubectl set selector" replaces the whole selector (app=shop
# is lost), and shop-blue is deleted instead of scaled to 0.
# Expected: checks 2 and 4 fail (service selector, shop-blue kept at 0).
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: shop-green
  namespace: bluegreen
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
        volumeMounts:
        - name: html
          mountPath: /usr/share/nginx/html
      volumes:
      - name: html
        configMap:
          name: shop-green
YAML
kubectl -n bluegreen rollout status deployment shop-green --timeout=120s
kubectl -n bluegreen set selector service shop color=green
kubectl -n bluegreen delete deployment shop-blue
for _ in $(seq 60); do
  n=$(kubectl -n bluegreen get pods -l app=shop,color=blue --no-headers 2>/dev/null | wc -l)
  [[ $n -eq 0 ]] && break
  sleep 2
done
