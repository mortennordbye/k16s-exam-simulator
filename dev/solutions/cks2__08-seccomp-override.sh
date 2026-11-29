#!/usr/bin/env bash
# Reference solution for cks2/08-seccomp-override
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks2-seccomp
cat > /opt/cks2-seccomp/seccomp-override.yaml <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: seccomp-override
  namespace: seccomp-override
spec:
  nodeName: controlplane
  securityContext:
    seccompProfile:
      type: RuntimeDefault
  containers:
  - name: app
    image: nginx:alpine
    securityContext:
      seccompProfile:
        type: Localhost
        localhostProfile: profiles/allow-read.json
EOF
kubectl delete -f /opt/cks2-seccomp/seccomp-override.yaml --ignore-not-found --wait=true
kubectl apply -f /opt/cks2-seccomp/seccomp-override.yaml
