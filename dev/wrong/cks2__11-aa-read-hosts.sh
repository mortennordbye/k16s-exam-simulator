#!/usr/bin/env bash
# Wrong answer for cks2/11-aa-read-hosts: /proc/sys/** gets a read rule instead of a deny write rule
export KUBECONFIG=/etc/kubernetes/admin.conf
cat > /etc/apparmor.d/k8s-read-hosts <<'EOF'
#include <tunables/global>

profile k8s-read-hosts flags=(attach_disconnected,mediate_deleted) {
  #include <abstractions/base>
  file,
  network,
  capability,
  /etc/hosts r,
  /proc/sys/** r,
}
EOF
apparmor_parser -r -W /etc/apparmor.d/k8s-read-hosts
mkdir -p /opt/cks2-apparmor
kubectl -n apparmor-hosts delete pod hosts-check --ignore-not-found --wait=true
cat > /opt/cks2-apparmor/hosts-check.yaml <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: hosts-check
  namespace: apparmor-hosts
spec:
  nodeName: controlplane
  containers:
  - name: app
    image: busybox:latest
    command: ["sleep", "3600"]
    securityContext:
      appArmorProfile:
        type: Localhost
        localhostProfile: k8s-read-hosts
EOF
kubectl apply -f /opt/cks2-apparmor/hosts-check.yaml
kubectl -n apparmor-hosts wait --for=condition=Ready pod/hosts-check --timeout=120s
