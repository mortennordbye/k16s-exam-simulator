#!/usr/bin/env bash
# Reference solution for cks2/10-seccomp-mount
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /var/lib/kubelet/seccomp/profiles /opt/cks2-seccomp
cat > /var/lib/kubelet/seccomp/profiles/block-mount.json <<'EOF'
{
  "defaultAction": "SCMP_ACT_ALLOW",
  "syscalls": [
    {
      "names": ["mount", "umount2"],
      "action": "SCMP_ACT_ERRNO"
    }
  ]
}
EOF
cp /var/lib/kubelet/seccomp/profiles/block-mount.json /opt/cks2-seccomp/block-mount.json
kubectl -n seccomp-mount patch deployment mount-block --type=merge -p '{"spec":{"template":{"spec":{"securityContext":{"seccompProfile":{"type":"Localhost","localhostProfile":"profiles/block-mount.json"}}}}}}'
kubectl -n seccomp-mount rollout status deployment mount-block --timeout=180s
