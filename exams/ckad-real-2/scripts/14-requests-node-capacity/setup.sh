#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=capacity
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
# Remove an earlier attempt: the Deployment, its ReplicaSets and pods, the answer file. An older
# version of this task asked for LimitRange defaults: remove LimitRanges too, they change new pods.
kubectl -n $NS delete limitrange --all --ignore-not-found >/dev/null
kubectl -n $NS delete deployment batch-worker --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=batch-worker --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
rm -rf /opt/course/14
mkdir -p /opt/course/14
chown -R candidate:candidate /opt/course/14
cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: batch-worker
  namespace: capacity
spec:
  replicas: 0
  selector:
    matchLabels: {app: batch-worker}
  template:
    metadata:
      labels: {app: batch-worker}
    spec:
      nodeSelector:
        kubernetes.io/hostname: node02
      containers:
      - name: worker
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
YAML
echo "Environment ready: deployment batch-worker (0 replicas, pinned to node02) in namespace capacity"
