#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

kubectl create namespace billing --dry-run=client -o yaml | kubectl apply -f -
kubectl -n billing create serviceaccount report-exporter --dry-run=client -o yaml | kubectl apply -f -
for s in stripe-api-key ledger-db-password smtp-relay; do
  kubectl -n billing delete secret "$s" --ignore-not-found >/dev/null
done
kubectl -n billing create secret generic stripe-api-key --from-literal=key=sk_live_51Hk9xQ2bE
kubectl -n billing create secret generic ledger-db-password --from-literal=password=L3dg3rDb!
kubectl -n billing create secret generic smtp-relay --from-literal=password=smtp-77a1

# Remove the answer of an earlier attempt.
kubectl -n billing delete rolebinding stripe-key-reader --ignore-not-found >/dev/null
kubectl -n billing delete role stripe-key-reader --ignore-not-found >/dev/null

# Shared ClusterRole and the binding that also serves the audit user.
kubectl delete clusterrole secret-reader --ignore-not-found >/dev/null
kubectl delete clusterrolebinding secret-readers --ignore-not-found >/dev/null
cat <<'Y' | kubectl apply -f -
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: secret-reader
rules:
- apiGroups: [""]
  resources: ["secrets"]
  verbs: ["get", "list", "watch"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: secret-readers
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: secret-reader
subjects:
- kind: User
  apiGroup: rbac.authorization.k8s.io
  name: audit-bot
- kind: ServiceAccount
  name: report-exporter
  namespace: billing
Y
echo "Environment ready: ServiceAccount billing/report-exporter reads all secrets through ClusterRoleBinding secret-readers"
