#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=monitoring
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
kubectl -n $NS create serviceaccount scraper --dry-run=client -o yaml | kubectl apply -f -
kubectl -n $NS patch serviceaccount scraper --type=json -p '[{"op":"remove","path":"/automountServiceAccountToken"}]' >/dev/null 2>&1 || true
kubectl create clusterrolebinding scraper-edit --clusterrole=edit --serviceaccount=$NS:scraper \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n $NS delete rolebinding scraper-rb --ignore-not-found >/dev/null
kubectl -n $NS delete role scraper-role --ignore-not-found >/dev/null
# Remove an earlier attempt, including its ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment scraper --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=scraper --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n $NS create configmap scrape-config --from-literal=interval=30s --dry-run=client -o yaml | kubectl apply -f -
kubectl -n $NS create configmap alert-rules --from-literal=rule=up --dry-run=client -o yaml | kubectl apply -f -
cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: scraper
  namespace: monitoring
spec:
  replicas: 1
  selector:
    matchLabels: {app: scraper}
  template:
    metadata:
      labels: {app: scraper}
    spec:
      serviceAccountName: scraper
      containers:
      - name: scraper
        image: busybox:1.37
        command: ["sleep", "infinity"]
YAML
echo "Environment ready: ServiceAccount monitoring/scraper bound to ClusterRole edit, deployment scraper"
