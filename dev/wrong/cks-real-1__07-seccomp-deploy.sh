#!/usr/bin/env bash
# Wrong answer for cks-real-1/07-seccomp-deploy: sets RuntimeDefault in the container securityContext instead of at pod level
export KUBECONFIG=/etc/kubernetes/admin.conf
C=$(kubectl -n seccomp-apps get deployment seccomp-app -o jsonpath='{.spec.template.spec.containers[0].name}')
kubectl -n seccomp-apps patch deployment seccomp-app -p "{\"spec\":{\"template\":{\"spec\":{\"containers\":[{\"name\":\"$C\",\"securityContext\":{\"seccompProfile\":{\"type\":\"RuntimeDefault\"}}}]}}}}"
kubectl -n seccomp-apps rollout status deployment seccomp-app --timeout=120s
