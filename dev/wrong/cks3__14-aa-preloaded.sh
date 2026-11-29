#!/usr/bin/env bash
# Wrong answer for cks3/14-aa-preloaded: saves the pod labels instead of the annotations
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n apparmor-3 delete pod proc-guard --ignore-not-found --wait=true
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: proc-guard
  namespace: apparmor-3
  annotations:
    container.apparmor.security.beta.kubernetes.io/app: localhost/k8s-no-proc-write
spec:
  nodeName: controlplane
  containers:
  - name: app
    image: busybox:latest
    command: ["sleep", "3600"]
EOF
kubectl -n apparmor-3 wait --for=condition=Ready pod/proc-guard --timeout=120s
mkdir -p /opt/cks3-apparmor
kubectl get pod proc-guard -n apparmor-3 -o jsonpath='{.metadata.labels}' > /opt/cks3-apparmor/proc-guard-annotations.txt
