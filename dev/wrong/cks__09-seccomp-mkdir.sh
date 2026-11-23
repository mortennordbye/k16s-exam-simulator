#!/usr/bin/env bash
# Wrong answer for cks/09-seccomp-mkdir: profile blocks only mkdir, not mkdirat
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /var/lib/kubelet/seccomp/profiles /opt/cks-seccomp
cat > /var/lib/kubelet/seccomp/profiles/block-mkdir.json <<'EOF'
{
  "defaultAction": "SCMP_ACT_ALLOW",
  "syscalls": [
    {"names": ["mkdir"], "action": "SCMP_ACT_ERRNO"}
  ]
}
EOF
cp /var/lib/kubelet/seccomp/profiles/block-mkdir.json /opt/cks-seccomp/block-mkdir.json
kubectl delete pod seccomp-mkdir --ignore-not-found --wait=true
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata: {name: seccomp-mkdir, namespace: default}
spec:
  nodeName: controlplane
  securityContext:
    seccompProfile: {type: Localhost, localhostProfile: profiles/block-mkdir.json}
  containers:
  - name: seccomp-mkdir
    image: busybox:latest
    command: ["sleep", "3600"]
EOF
kubectl wait --for=condition=Ready pod/seccomp-mkdir --timeout=120s
kubectl exec seccomp-mkdir -- mkdir /tmp/x || true
