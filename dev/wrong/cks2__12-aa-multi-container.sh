#!/usr/bin/env bash
# Wrong answer for cks2/12-aa-multi-container: one pod-level profile k8s-readonly, so c2 does not get k8s-tmpwrite
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks2-apparmor
cat > /opt/cks2-apparmor/multi-aa.yaml <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: multi-aa
  namespace: apparmor-multi
spec:
  nodeName: controlplane
  securityContext:
    appArmorProfile:
      type: Localhost
      localhostProfile: k8s-readonly
  containers:
  - name: c1
    image: busybox:latest
    command: ["sleep", "3600"]
  - name: c2
    image: busybox:latest
    command: ["sleep", "3600"]
EOF
kubectl delete -f /opt/cks2-apparmor/multi-aa.yaml --ignore-not-found --wait=true
kubectl apply -f /opt/cks2-apparmor/multi-aa.yaml
kubectl -n apparmor-multi wait --for=condition=Ready pod/multi-aa --timeout=120s
