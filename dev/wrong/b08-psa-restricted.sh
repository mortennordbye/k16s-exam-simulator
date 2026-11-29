#!/usr/bin/env bash
# Wrong answer for cks-bank/b08-psa-restricted: no seccompProfile, so restricted rejects the new pods and the old ones stay
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl label ns secure-apps pod-security.kubernetes.io/enforce=restricted pod-security.kubernetes.io/warn=restricted --overwrite
kubectl -n secure-apps patch deployment web --type=strategic -p '{"spec":{"template":{"spec":{"securityContext":{"runAsNonRoot":true},"containers":[{"name":"web","securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}}]}}}}'
kubectl -n secure-apps rollout status deployment web --timeout=60s || true
