#!/usr/bin/env bash
# Reference solution for cks2/12-aa-multi-container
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
  containers:
  - name: c1
    image: busybox:latest
    command: ["sleep", "3600"]
    securityContext:
      appArmorProfile:
        type: Localhost
        localhostProfile: k8s-readonly
  - name: c2
    image: busybox:latest
    command: ["sleep", "3600"]
    securityContext:
      appArmorProfile:
        type: Localhost
        localhostProfile: k8s-tmpwrite
EOF
kubectl delete -f /opt/cks2-apparmor/multi-aa.yaml --ignore-not-found --wait=true
kubectl apply -f /opt/cks2-apparmor/multi-aa.yaml
kubectl -n apparmor-multi wait --for=condition=Ready pod/multi-aa --timeout=120s
