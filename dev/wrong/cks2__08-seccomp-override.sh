#!/usr/bin/env bash
# Wrong answer for cks2/08-seccomp-override: Localhost profile set at pod level only, no RuntimeDefault pod default and no container override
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
      type: Localhost
      localhostProfile: profiles/allow-read.json
  containers:
  - name: app
    image: nginx:alpine

EOF
kubectl delete -f /opt/cks2-seccomp/seccomp-override.yaml --ignore-not-found --wait=true
kubectl apply -f /opt/cks2-seccomp/seccomp-override.yaml
