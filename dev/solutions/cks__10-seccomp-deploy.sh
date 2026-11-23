#!/usr/bin/env bash
# Reference solution for cks/10-seccomp-deploy
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n seccomp-apps patch deployment seccomp-app -p '{"spec":{"template":{"spec":{"securityContext":{"seccompProfile":{"type":"RuntimeDefault"}}}}}}'
kubectl -n seccomp-apps rollout status deployment seccomp-app --timeout=180s
mkdir -p /opt/cks-seccomp
echo RuntimeDefault > /opt/cks-seccomp/seccomp-type.txt
