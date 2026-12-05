#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

PROFILE_PATH="/var/lib/kubelet/seccomp/profiles/block-mkdir.json"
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
assert d.get('defaultAction') in ('SCMP_ACT_ALLOW','SCMP_ACT_LOG'), \
  f'defaultAction must be SCMP_ACT_ALLOW or SCMP_ACT_LOG, got {d.get(\"defaultAction\")}'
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
  echo "FAIL: $PROFILE_PATH has incorrect content — need defaultAction=SCMP_ACT_ALLOW (or SCMP_ACT_LOG) and SCMP_ACT_ERRNO for mkdir+mkdirat"
  exit 1
fi

# Check pod is Running
STATUS=$(kubectl get pod "$POD" -o jsonpath='{.status.phase}/{.spec.nodeName}' 2>/dev/null)
if [[ "$STATUS" != "Running/controlplane" ]]; then
  echo "FAIL: pod $POD is not Running on node controlplane (status/node: ${STATUS:-not found})"
  exit 1
fi

# Check pod has Localhost seccomp with this profile
POD_JSON=$(kubectl get pod "$POD" -o json)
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

if ! kubectl -n default get pod seccomp-mkdir -o json 2>/dev/null | python3 -c '
import sys, json
c = json.load(sys.stdin)["spec"]["containers"][0]
assert c["image"] in ("busybox:latest", "docker.io/library/busybox:latest")
cmd = (c.get("command") or []) + (c.get("args") or [])
assert cmd == ["sleep", "3600"] or (len(cmd) == 3 and cmd[0] in ("sh", "/bin/sh") and cmd[1] == "-c" and cmd[2].strip() == "sleep 3600")
' 2>/dev/null; then
  echo "FAIL: pod seccomp-mkdir must use image busybox:latest and command sleep 3600"
  exit 1
fi

# Behaviour: mkdir must fail in the running pod
if [[ "${STATUS%%/*}" != "Running" ]] || kubectl exec "$POD" -- mkdir "/tmp/k16s-probe-$RANDOM" >/dev/null 2>&1; then
  echo "FAIL: mkdir still works in pod seccomp-mkdir: the profile is not active"
  exit 1
fi

echo "PASS: block-mkdir.json seccomp profile is correct and applied to pod seccomp-mkdir"
