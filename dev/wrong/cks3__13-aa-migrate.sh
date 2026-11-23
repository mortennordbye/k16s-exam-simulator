#!/usr/bin/env bash
# Wrong answer for cks3/13-aa-migrate: localhostProfile is the file path, not the profile name, so the container cannot start
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks3-apparmor
cat > /opt/cks3-apparmor/legacy-secure.yaml <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: legacy-secure
  namespace: apparmor-migrate
spec:
  nodeName: controlplane
  containers:
  - name: app
    image: busybox:latest
    command: ["sleep", "3600"]
    securityContext:
      appArmorProfile:
        type: Localhost
        localhostProfile: /etc/apparmor.d/k8s-deny-proc
EOF
kubectl -n apparmor-migrate delete pod legacy-secure --ignore-not-found --wait=true
kubectl apply -f /opt/cks3-apparmor/legacy-secure.yaml
sleep 15
