#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

PROFILE="k8s-deny-etc"
POD="deny-etc-pod"

# Check profile is loaded
if ! aa-status --json 2>/dev/null | python3 -c "
import sys,json
d=json.load(sys.stdin)
profs=d.get('profiles',{})
assert '$PROFILE' in profs, f'profile $PROFILE not found in aa-status; loaded: {list(profs.keys())[:10]}'
print('ok')
" 2>/dev/null | grep -q ok; then
  echo "FAIL: AppArmor profile $PROFILE is not loaded — run: apparmor_parser -r -W /etc/apparmor.d/k8s-deny-etc"
  exit 1
fi

# Check pod is Running
STATUS=$(kubectl get pod "$POD" -o jsonpath='{.status.phase}' 2>/dev/null)
if [[ "$STATUS" != "Running" ]]; then
  echo "FAIL: pod $POD is not Running (status: ${STATUS:-not found})"
  exit 1
fi

POD_JSON=$(kubectl get pod "$POD" -o json 2>/dev/null)

# Check AppArmor profile is applied to container deny-etc
# (annotation, container securityContext.appArmorProfile, or pod-level appArmorProfile)
if ! python3 -c "
import sys,json
d=json.load(sys.stdin)
profile='$PROFILE'
spec=d.get('spec',{})
c=next(c for c in spec.get('containers',[]) if c.get('name')=='deny-etc')
eff=(c.get('securityContext') or {}).get('appArmorProfile')
ann=(d.get('metadata',{}).get('annotations') or {}).get('container.apparmor.security.beta.kubernetes.io/deny-etc')
if not eff and ann:
  eff={'type':'Localhost','localhostProfile':ann[len('localhost/'):]} if ann.startswith('localhost/') else {'type':ann}
if not eff:
  eff=(spec.get('securityContext') or {}).get('appArmorProfile') or {}
assert eff.get('type')=='Localhost' and eff.get('localhostProfile')==profile
print('ok')
" <<< "$POD_JSON" 2>/dev/null | grep -q ok; then
  echo "FAIL: pod $POD does not have AppArmor profile $PROFILE applied to container deny-etc"
  exit 1
fi

# Container deny-etc: image busybox:latest, command sleep 3600
if ! python3 -c "
import sys,json,re
d=json.load(sys.stdin)
c=next(c for c in d['spec']['containers'] if c.get('name')=='deny-etc')
img=c.get('image','')
img=re.sub(r'^(docker\.io/)?(library/)?','',img)
img=img if ':' in img else img+':latest'
assert img=='busybox:latest', img
cmd=' '.join(' '.join((c.get('command') or [])+(c.get('args') or [])).split())
assert re.search(r'(^|[\s/])sleep 3600$', cmd), cmd
print('ok')
" <<< "$POD_JSON" 2>/dev/null | grep -q ok; then
  echo "FAIL: pod $POD needs a container named deny-etc with image busybox:latest and command sleep 3600"
  exit 1
fi

# Pod pinned to controlplane
if [[ "$(kubectl get pod "$POD" -o jsonpath='{.spec.nodeName}' 2>/dev/null)" != "controlplane" ]]; then
  echo "FAIL: pod $POD is not on node controlplane (nodeName: controlplane)"
  exit 1
fi

# Live test: the profile must really block writes to /etc in the container
AA_OUT=$(timeout 20 kubectl exec "$POD" -c deny-etc -- sh -c 'echo k16s > /etc/k16s-aa-check' 2>&1)
if ! grep -qi "permission denied" <<< "$AA_OUT"; then
  echo "FAIL: a write to /etc in container deny-etc is not denied (profile not enforced?)"
  exit 1
fi

# Check test output file exists and shows permission denied
if [[ ! -f /opt/cks-apparmor/deny-etc-test.txt ]]; then
  echo "FAIL: test output not saved to /opt/cks-apparmor/deny-etc-test.txt"
  exit 1
fi

if ! grep -qi "permission denied\|operation not permitted" /opt/cks-apparmor/deny-etc-test.txt; then
  echo "FAIL: /opt/cks-apparmor/deny-etc-test.txt does not show write was denied (expected 'Permission denied')"
  exit 1
fi

# The file must hold the output of the given command (it ends with "done")
if ! grep -qx "done" /opt/cks-apparmor/deny-etc-test.txt; then
  echo "FAIL: /opt/cks-apparmor/deny-etc-test.txt is not the output of the given exec command (no 'done' line)"
  exit 1
fi

echo "PASS: AppArmor profile k8s-deny-etc loaded and applied to pod deny-etc-pod; /etc writes are blocked"
