#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=rolling
STATE=/var/lib/k16s-ckad
mkdir -p $STATE
rm -f $STATE/m2-6-uid
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt. Old ReplicaSets must go too: a new Deployment would adopt them and keep their revisions.
kubectl -n $NS delete deployment api --ignore-not-found --wait=false >/dev/null
kubectl -n $NS delete rs,pods -l app=api --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
for _ in $(seq 60); do
  left=$(kubectl -n $NS get deployment,rs -o name 2>/dev/null | grep -E '^(deployment.apps/api|replicaset.apps/api-)' || true)
  [[ -z "$left" ]] && break
  kubectl -n $NS delete rs -l app=api --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
  sleep 0.5
done
cat <<'YAML' | kubectl apply -f - >/dev/null
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api
  namespace: rolling
spec:
  replicas: 4
  selector:
    matchLabels: {app: api}
  template:
    metadata:
      labels: {app: api}
    spec:
      containers:
      - name: nginx
        image: nginx:1.26-alpine
        ports:
        - containerPort: 80
YAML
# Keep the UID for the "do not delete" check.
kubectl -n $NS get deployment api -o jsonpath='{.metadata.uid}' > $STATE/m2-6-uid.tmp
mv $STATE/m2-6-uid.tmp $STATE/m2-6-uid
echo "Environment ready: deployment api (4 replicas, container nginx, nginx:1.26-alpine) in namespace rolling"
