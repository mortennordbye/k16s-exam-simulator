#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=ledger
STATE=/var/lib/k16s-ckad
mkdir -p $STATE
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including its ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment ledger-api --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=ledger-api --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
cat <<'YAML' | kubectl apply -f - >/dev/null
apiVersion: apps/v1
kind: Deployment
metadata:
  name: ledger-api
  namespace: ledger
spec:
  replicas: 2
  selector:
    matchLabels: {app: ledger-api}
  template:
    metadata:
      labels: {app: ledger-api}
    spec:
      containers:
      - name: app
        image: busybox:1.37
        command:
        - sh
        - -c
        - 'mkdir -p /var/log/app; i=0; while true; do i=$((i+1)); echo "$(date) ledger entry $i" >> /var/log/app/app.log; sleep 2; done'
YAML
# Keep the original container app (image, command, args) for the "do not change" check.
kubectl -n $NS get deployment ledger-api -o json | python3 -c '
import sys, json
c = [c for c in json.load(sys.stdin)["spec"]["template"]["spec"]["containers"] if c["name"] == "app"][0]
print(json.dumps({k: c.get(k) for k in ("image", "command", "args")}))' > $STATE/3-app.json
echo "Environment ready: deployment ledger-api in namespace ledger writes to /var/log/app/app.log"
