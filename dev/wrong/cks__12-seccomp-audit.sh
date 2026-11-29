#!/usr/bin/env bash
# Wrong answer for cks/12-seccomp-audit: profile logs only write, not writev
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /var/lib/kubelet/seccomp/profiles /opt/cks-seccomp
cat > /var/lib/kubelet/seccomp/profiles/audit-write.json <<'EOF'
{
  "defaultAction": "SCMP_ACT_ALLOW",
  "syscalls": [
    {"names": ["write"], "action": "SCMP_ACT_LOG"}
  ]
}
EOF
cp /var/lib/kubelet/seccomp/profiles/audit-write.json /opt/cks-seccomp/audit-write.json
kubectl delete pod audit-write --ignore-not-found --wait=true
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata: {name: audit-write, namespace: default}
spec:
  nodeName: controlplane
  securityContext:
    seccompProfile: {type: Localhost, localhostProfile: profiles/audit-write.json}
  containers:
  - name: audit-write
    image: busybox:latest
    command: ["sleep", "3600"]
EOF
kubectl wait --for=condition=Ready pod/audit-write --timeout=120s
