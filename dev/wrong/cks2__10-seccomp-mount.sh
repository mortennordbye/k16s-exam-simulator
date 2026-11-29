#!/usr/bin/env bash
# Wrong answer for cks2/10-seccomp-mount: seccompProfile set on the container, not at the pod level as the task says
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
# start from a template without a pod-level profile (an earlier run may have set one)
kubectl -n seccomp-mount patch deployment mount-block --type=json -p '[{"op":"remove","path":"/spec/template/spec/securityContext/seccompProfile"}]' 2>/dev/null || true
kubectl -n seccomp-mount patch deployment mount-block --type=merge -p '{"spec":{"template":{"spec":{"containers":[{"name":"app","image":"nginx:alpine","securityContext":{"seccompProfile":{"type":"Localhost","localhostProfile":"profiles/block-mount.json"}}}]}}}}'
kubectl -n seccomp-mount rollout status deployment mount-block --timeout=180s
