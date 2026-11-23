#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

DEPLOY="seccomp-app"
NS="seccomp-apps"

READY=$(kubectl get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
DESIRED=$(kubectl get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.spec.replicas}' 2>/dev/null)
if [[ "$READY" != "$DESIRED" || -z "$READY" ]]; then
  echo "FAIL: deployment $DEPLOY in $NS not ready (${READY:-0}/$DESIRED)"
  exit 1
fi

# Check seccompProfile.type=RuntimeDefault on pod template
TYPE=$(kubectl get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.securityContext.seccompProfile.type}' 2>/dev/null)
if [[ "$TYPE" != "RuntimeDefault" ]]; then
  echo "FAIL: deployment pod template seccompProfile.type is '${TYPE:-unset}', expected RuntimeDefault"
  exit 1
fi

if [[ ! -f /opt/cks-seccomp/seccomp-type.txt ]]; then
  echo "FAIL: seccomp type not saved to /opt/cks-seccomp/seccomp-type.txt"
  exit 1
fi

if ! grep -q "RuntimeDefault" /opt/cks-seccomp/seccomp-type.txt; then
  echo "FAIL: /opt/cks-seccomp/seccomp-type.txt does not contain 'RuntimeDefault'"
  exit 1
fi

# Rollout complete: all replicas are updated pods, no old pods left
if ! kubectl get deployment "$DEPLOY" -n "$NS" -o json 2>/dev/null | python3 -c "
import sys,json
d=json.load(sys.stdin)
st=d.get('status',{}); r=d['spec'].get('replicas',1)
assert st.get('observedGeneration',0)>=d['metadata']['generation']
assert st.get('updatedReplicas',0)==r and st.get('availableReplicas',0)==r and st.get('replicas',0)==r
print('ok')
" 2>/dev/null | grep -q ok; then
  echo "FAIL: rollout of deployment $DEPLOY is not complete (old pods still run or new pods not available)"
  exit 1
fi

echo "PASS: deployment seccomp-app uses RuntimeDefault seccomp; all replicas ready"
