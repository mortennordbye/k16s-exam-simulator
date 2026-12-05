#!/usr/bin/env bash
# Alternative valid answer for cks-real-3/05-seccomp-mount: defaultAction
# SCMP_ACT_LOG.
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /var/lib/kubelet/seccomp/profiles
cat > /var/lib/kubelet/seccomp/profiles/block-mount.json <<'JSON'
{"defaultAction": "SCMP_ACT_LOG", "syscalls": [{"names": ["mount", "umount2"], "action": "SCMP_ACT_ERRNO"}]}
JSON
kubectl -n seccomp-mount patch deployment mount-block --type=merge -p '{"spec":{"template":{"spec":{"securityContext":{"seccompProfile":{"type":"Localhost","localhostProfile":"profiles/block-mount.json"}}}}}}'
# New pods load the changed profile file.
kubectl -n seccomp-mount rollout restart deployment mount-block
kubectl -n seccomp-mount rollout status deployment mount-block --timeout=90s
