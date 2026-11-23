#!/usr/bin/env bash
# Wrong answer for cks-real-2/04-rbac-serviceaccount: puts deployments in the core API group "" instead of "apps"
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl delete clusterrolebinding deployer-admin --ignore-not-found
kubectl apply -f - <<'Y'
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: deployer-role
  namespace: ci
rules:
- apiGroups: [""]
  resources: ["deployments", "pods"]
  verbs: ["get", "list", "watch", "create", "update", "patch"]
Y
kubectl -n ci create rolebinding deployer-rb --role=deployer-role --serviceaccount=ci:deployer --dry-run=client -o yaml | kubectl apply -f -
kubectl -n ci patch deployment ci-runner -p '{"spec":{"template":{"spec":{"automountServiceAccountToken":false,"serviceAccountName":"deployer"}}}}'
kubectl -n ci rollout status deployment ci-runner --timeout=180s
