#!/usr/bin/env bash
# Wrong answer for cks-real-2/10-psa-restricted: sets only the enforce label and forgets the warn label
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl label namespace secure-apps pod-security.kubernetes.io/enforce=restricted --overwrite
kubectl -n secure-apps patch deployment web --type=strategic -p '{"spec":{"template":{"spec":{"securityContext":{"runAsNonRoot":true,"seccompProfile":{"type":"RuntimeDefault"}},"containers":[{"name":"web","securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}}]}}}}'
kubectl -n secure-apps rollout status deployment web --timeout=180s
