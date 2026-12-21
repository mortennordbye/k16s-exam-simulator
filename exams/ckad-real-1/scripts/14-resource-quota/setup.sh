#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=quota-team
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
# Remove an earlier attempt, including its ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment worker --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=worker --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n $NS delete resourcequota,limitrange --all --ignore-not-found >/dev/null
cat <<'YAML' | kubectl apply -f -
apiVersion: v1
kind: ResourceQuota
metadata:
  name: team-quota
  namespace: quota-team
spec:
  hard:
    requests.cpu: "1"
    requests.memory: 1Gi
    limits.cpu: "2"
    limits.memory: 2Gi
YAML
# The quota admission only enforces a quota after the quota controller has filled in its status.
# Without this wait the first pods could be created without resources.
for _ in $(seq 1 30); do
  [[ -n "$(kubectl -n $NS get resourcequota team-quota -o jsonpath='{.status.hard.limits\.memory}' 2>/dev/null)" ]] && break
  sleep 1
done
cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: worker
  namespace: quota-team
spec:
  replicas: 4
  selector:
    matchLabels: {app: worker}
  template:
    metadata:
      labels: {app: worker}
    spec:
      containers:
      - name: worker
        image: nginx:1.27-alpine
YAML
mkdir -p /var/lib/k16s-ckad
kubectl -n $NS get resourcequota team-quota -o json | python3 -c '
import sys, json, hashlib
print(hashlib.sha256(json.dumps(json.load(sys.stdin)["spec"], sort_keys=True).encode()).hexdigest())' \
  > /var/lib/k16s-ckad/14-quota.sha256
echo "Environment ready: ResourceQuota team-quota and deployment worker (no pods) in namespace quota-team"
