#!/usr/bin/env bash
# Reference solution for ckad-real-1/13-sa-rbac-logs
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'YAML' | kubectl apply -f -
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: monitor-role
  namespace: observe
rules:
- apiGroups: [""]
  resources: ["pods"]
  verbs: ["list"]
- apiGroups: [""]
  resources: ["configmaps"]
  verbs: ["get"]
YAML
kubectl -n observe create rolebinding monitor-rb --role=monitor-role --serviceaccount=observe:monitor-sa
kubectl -n observe set serviceaccount deployment pod-monitor monitor-sa
kubectl -n observe rollout status deployment pod-monitor --timeout=120s
sleep 3
kubectl -n observe logs deploy/pod-monitor --tail=2
