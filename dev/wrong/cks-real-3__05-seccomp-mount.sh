#!/usr/bin/env bash
# Wrong answer for cks-real-3/05-seccomp-mount: blocks only mount and forgets umount2
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /var/lib/kubelet/seccomp/profiles
cat > /var/lib/kubelet/seccomp/profiles/block-mount.json <<'Y'
{"defaultAction": "SCMP_ACT_ALLOW", "syscalls": [{"names": ["mount"], "action": "SCMP_ACT_ERRNO"}]}
Y
kubectl -n seccomp-mount patch deployment mount-block --type=merge -p '{"spec":{"template":{"spec":{"securityContext":{"seccompProfile":{"type":"Localhost","localhostProfile":"profiles/block-mount.json"}}}}}}'
kubectl -n seccomp-mount rollout status deployment mount-block --timeout=120s
