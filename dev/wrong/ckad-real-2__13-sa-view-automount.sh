#!/usr/bin/env bash
# Wrong answer for ckad-real-2/13-sa-view-automount: a ClusterRoleBinding auditor-view instead of a RoleBinding
# (view in all namespaces). The ServiceAccount and the Deployment are right.
# Expected: 2, 4 (no RoleBinding auditor-view; access outside namespace auditing). 1, 3, 5, 6 pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'YAML' | kubectl apply -f -
apiVersion: v1
kind: ServiceAccount
metadata:
  name: auditor-sa
  namespace: auditing
automountServiceAccountToken: false
YAML
kubectl create clusterrolebinding auditor-view --clusterrole=view --serviceaccount=auditing:auditor-sa
kubectl -n auditing set serviceaccount deployment auditor auditor-sa
kubectl -n auditing rollout status deployment auditor --timeout=120s
sleep 3
