#!/usr/bin/env bash
# Wrong answer for cks2/07-aa-custom-profile: profile has no deny rule for /etc/**, so file, lets the container write /etc
export KUBECONFIG=/etc/kubernetes/admin.conf
cat > /etc/apparmor.d/k8s-allow-tmp <<'EOF'
#include <tunables/global>

profile k8s-allow-tmp flags=(attach_disconnected,mediate_deleted) {
  #include <abstractions/base>
  file,
  network,
  capability,
  /tmp/** rw,

}
EOF
apparmor_parser -r -W /etc/apparmor.d/k8s-allow-tmp
mkdir -p /opt/cks2-apparmor
cat > /opt/cks2-apparmor/tmp-writer.yaml <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: tmp-writer
  namespace: apparmor-2
spec:
  nodeName: controlplane
  containers:
  - name: app
    image: busybox:latest
    command: ["sleep", "3600"]
    securityContext:
      appArmorProfile:
        type: Localhost
        localhostProfile: k8s-allow-tmp
EOF
kubectl delete -f /opt/cks2-apparmor/tmp-writer.yaml --ignore-not-found --wait=true
kubectl apply -f /opt/cks2-apparmor/tmp-writer.yaml
kubectl -n apparmor-2 wait --for=condition=Ready pod/tmp-writer --timeout=120s
