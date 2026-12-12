#!/usr/bin/env bash
# Wrong answer for cks-real-4/04-rbac-sa-projected-token: two rules: keys (the second replaces
# the first), resourceNames with list, and automount off without the projected token
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl delete clusterrolebinding scraper-edit
cat <<'YAML' | kubectl apply -f -
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: scraper-role
  namespace: monitoring
rules:
- apiGroups: [""]
  resources: ["pods", "services"]
  verbs: ["get", "list", "watch"]
rules:
- apiGroups: [""]
  resources: ["configmaps"]
  resourceNames: ["scrape-config"]
  verbs: ["get", "list"]
YAML
kubectl -n monitoring create rolebinding scraper-rb --role=scraper-role --serviceaccount=monitoring:scraper
kubectl -n monitoring patch deployment scraper --type=strategic -p '{"spec":{"template":{"spec":{"automountServiceAccountToken":false}}}}'
kubectl -n monitoring rollout status deployment scraper --timeout=120s
