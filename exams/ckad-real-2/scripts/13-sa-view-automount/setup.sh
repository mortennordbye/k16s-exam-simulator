#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=auditing
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
# Remove an earlier attempt: bindings (also ClusterRoleBindings for a ServiceAccount of this namespace),
# the ServiceAccount, the Deployment, its ReplicaSets and pods.
kubectl -n $NS delete rolebinding,role --all --ignore-not-found >/dev/null
for crb in $(kubectl get clusterrolebindings -o jsonpath='{range .items[*]}{.metadata.name}{" "}{range .subjects[*]}{.kind}/{.namespace}/{.name}{" "}{end}{"\n"}{end}' |
             awk '/ServiceAccount\/auditing\// {print $1}'); do
  kubectl delete clusterrolebinding "$crb" --ignore-not-found >/dev/null
done
kubectl -n $NS delete deployment auditor --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=auditor --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n $NS delete serviceaccount auditor-sa --ignore-not-found >/dev/null
cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: auditor
  namespace: auditing
spec:
  replicas: 1
  selector:
    matchLabels: {app: auditor}
  template:
    metadata:
      labels: {app: auditor}
    spec:
      terminationGracePeriodSeconds: 2
      containers:
      - name: auditor
        image: busybox:1.37
        command: ["sh", "-c", "while true; do date; sleep 30; done"]
YAML
echo "Environment ready: deployment auditor in namespace auditing"
