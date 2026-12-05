#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

PROFILE_PATH="/var/lib/kubelet/seccomp/profiles/block-mkdir.json"
COPY_PATH="/opt/cks-seccomp/block-mkdir.json"
POD="seccomp-mkdir"

# Check profile file exists
if [[ ! -f "$PROFILE_PATH" ]]; then
  echo "FAIL: seccomp profile not found at $PROFILE_PATH"
  exit 1
fi

# Validate profile content
if ! python3 -c "
import json,sys
with open('$PROFILE_PATH') as f:
  d=json.load(f)
assert d.get('defaultAction')=='SCMP_ACT_ALLOW', \
  f'defaultAction must be SCMP_ACT_ALLOW, got {d.get(\"defaultAction\")}'
syscalls=d.get('syscalls',[])
assert syscalls, 'syscalls array is empty'
blocked=set()
for s in syscalls:
  if s.get('action')=='SCMP_ACT_ERRNO':
    blocked.update(s.get('names',[]))
assert 'mkdir' in blocked, f'mkdir not in SCMP_ACT_ERRNO syscalls, got {blocked}'
assert 'mkdirat' in blocked, f'mkdirat not in SCMP_ACT_ERRNO syscalls, got {blocked}'
print('ok')
" 2>/dev/null | grep -q ok; then
  echo "FAIL: $PROFILE_PATH has incorrect content — need defaultAction=SCMP_ACT_ALLOW and SCMP_ACT_ERRNO for mkdir+mkdirat"
  exit 1
fi

# Check pod is Running
STATUS=$(kubectl get pod "$POD" -o jsonpath='{.status.phase}' 2>/dev/null)
if [[ "$STATUS" != "Running" ]]; then
  echo "FAIL: pod $POD is not Running (status: ${STATUS:-not found})"
  exit 1
fi

# Check pod has Localhost seccomp with this profile
POD_JSON=$(kubectl get pod "$POD" -o json 2>/dev/null)
if ! python3 -c "
import sys,json
d=json.load(sys.stdin)

# Every container must run with the profile: its own seccompProfile, or the
# pod-level one when the container sets none.
spec=d.get('spec') or {}
pod_sp=(spec.get('securityContext') or {}).get('seccompProfile') or {}
ctrs=spec.get('containers') or []
def eff(c):
  return (c.get('securityContext') or {}).get('seccompProfile') or pod_sp
if ctrs and all(eff(c).get('type')=='Localhost' and eff(c).get('localhostProfile','')=='profiles/block-mkdir.json' for c in ctrs):
  print('ok')
  sys.exit(0)

sys.exit(1)
" <<< "$POD_JSON" 2>/dev/null | grep -q ok; then
  echo "FAIL: pod $POD does not use Localhost seccomp profile profiles/block-mkdir.json"
  exit 1
fi

# Check copy
if [[ ! -f "$COPY_PATH" ]]; then
  echo "FAIL: profile not copied to $COPY_PATH"
  exit 1
fi

# Container: image busybox:latest, command sleep 3600
if ! python3 -c "
import sys,json,re
d=json.load(sys.stdin)
def ok(c):
  img=re.sub(r'^(docker\.io/)?(library/)?','',c.get('image',''))
  img=img if ':' in img else img+':latest'
  cmd=' '.join(' '.join((c.get('command') or [])+(c.get('args') or [])).split())
  return img=='busybox:latest' and re.search(r'(^|[\s/])sleep 3600$', cmd)
assert any(ok(c) for c in d['spec']['containers'])
print('ok')
" <<< "$POD_JSON" 2>/dev/null | grep -q ok; then
  echo "FAIL: pod $POD needs image busybox:latest and command sleep 3600"
  exit 1
fi

# Pod pinned to controlplane
if [[ "$(kubectl get pod "$POD" -o jsonpath='{.spec.nodeName}' 2>/dev/null)" != "controlplane" ]]; then
  echo "FAIL: pod $POD is not on node controlplane (nodeName: controlplane)"
  exit 1
fi

# Live test: mkdir in the pod must fail
MKDIR_OUT=$(timeout 20 kubectl exec "$POD" -- mkdir /tmp/k16s-mkdir-check 2>&1)
if ! grep -qi "not permitted\|permission denied" <<< "$MKDIR_OUT"; then
  echo "FAIL: mkdir in pod $POD is not blocked (profile not in effect?)"
  exit 1
fi

# The copy must have the same content as the profile
if ! python3 -c "
import json
assert json.load(open('$COPY_PATH'))==json.load(open('$PROFILE_PATH'))
print('ok')
" 2>/dev/null | grep -q ok; then
  echo "FAIL: $COPY_PATH is not the same profile as $PROFILE_PATH"
  exit 1
fi

echo "PASS: block-mkdir.json seccomp profile is correct and applied to pod seccomp-mkdir"
