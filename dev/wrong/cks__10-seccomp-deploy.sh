#!/usr/bin/env bash
# Wrong answer for cks/10-seccomp-deploy: RuntimeDefault on the container securityContext, not at pod level
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n seccomp-apps patch deployment seccomp-app --type=json -p '[{"op":"add","path":"/spec/template/spec/securityContext","value":{}},{"op":"add","path":"/spec/template/spec/containers/0/securityContext","value":{"seccompProfile":{"type":"RuntimeDefault"}}}]'
kubectl -n seccomp-apps rollout status deployment seccomp-app --timeout=180s
mkdir -p /opt/cks-seccomp
echo RuntimeDefault > /opt/cks-seccomp/seccomp-type.txt
