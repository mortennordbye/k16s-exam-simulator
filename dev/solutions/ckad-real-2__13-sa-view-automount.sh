#!/usr/bin/env bash
# Reference solution for ckad-real-2/13-sa-view-automount
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'YAML' | kubectl apply -f -
apiVersion: v1
kind: ServiceAccount
metadata:
  name: auditor-sa
  namespace: auditing
automountServiceAccountToken: false
YAML
kubectl -n auditing create rolebinding auditor-view --clusterrole=view --serviceaccount=auditing:auditor-sa
kubectl -n auditing set serviceaccount deployment auditor auditor-sa
kubectl -n auditing rollout status deployment auditor --timeout=120s
sleep 3
