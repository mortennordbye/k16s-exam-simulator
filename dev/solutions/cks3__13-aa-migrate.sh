#!/usr/bin/env bash
# Reference solution for cks3/13-aa-migrate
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
        localhostProfile: k8s-deny-proc
EOF
kubectl -n apparmor-migrate delete pod legacy-secure --ignore-not-found --wait=true
kubectl apply -f /opt/cks3-apparmor/legacy-secure.yaml
kubectl -n apparmor-migrate wait --for=condition=Ready pod/legacy-secure --timeout=120s
kubectl exec -n apparmor-migrate legacy-secure -- cat /proc/1/attr/current
