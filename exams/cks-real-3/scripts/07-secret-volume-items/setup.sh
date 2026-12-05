#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

kubectl create namespace checkout --dry-run=client -o yaml | kubectl apply -f -
# The default ServiceAccount may be missing while kube-controller-manager restarts
# (after an apiserver restart of another task): create it, the pod needs it.
kubectl -n checkout create serviceaccount default --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Undo an answer that turned the token off on the default ServiceAccount.
kubectl -n checkout patch serviceaccount default --type=json -p '[{"op":"remove","path":"/automountServiceAccountToken"}]' >/dev/null 2>&1 || true
kubectl -n checkout create secret generic gateway-creds \
  --from-literal=api-key=gw-live-4c1f9a7e2b \
  --from-literal=api-secret=S3cr3t-9d2e71 \
  --from-literal=webhook-token=whk-58ab0c33 \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n checkout delete pod checkout-api --ignore-not-found --now >/dev/null
cat <<'Y' | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata:
  name: checkout-api
  namespace: checkout
  labels: {app: checkout-api}
spec:
  containers:
  - name: api
    image: busybox:1.37
    command: ["sh", "-c", "sleep infinity"]
    envFrom:
    - secretRef:
        name: gateway-creds
Y
echo "Environment ready: pod checkout-api reads secret gateway-creds through environment variables"
