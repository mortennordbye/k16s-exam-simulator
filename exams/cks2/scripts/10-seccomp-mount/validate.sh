#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

# Check profile file exists and blocks mount
if [[ ! -f /var/lib/kubelet/seccomp/profiles/block-mount.json ]]; then
  echo "FAIL: /var/lib/kubelet/seccomp/profiles/block-mount.json not found"
  exit 1
fi
BLOCKS_MOUNT=$(python3 -c "
import json
d=json.load(open('/var/lib/kubelet/seccomp/profiles/block-mount.json'))
names=set()
for s in d.get('syscalls') or []:
    if s.get('action')=='SCMP_ACT_ERRNO':
        names.update(s.get('names') or [])
        if s.get('name'):
            names.add(s['name'])
print('ok' if {'mount','umount2'} <= names else 'missing')
" 2>/dev/null)
if [[ "$BLOCKS_MOUNT" != "ok" ]]; then
  echo "FAIL: block-mount.json does not block mount and umount2 with SCMP_ACT_ERRNO"
  exit 1
fi

DEFAULT_ACTION=$(python3 -c "import json; print(json.load(open('/var/lib/kubelet/seccomp/profiles/block-mount.json')).get('defaultAction',''))" 2>/dev/null)
if [[ "$DEFAULT_ACTION" != "SCMP_ACT_ALLOW" ]]; then
  echo "FAIL: block-mount.json defaultAction is not SCMP_ACT_ALLOW (got: ${DEFAULT_ACTION:-none})"
  exit 1
fi

# Check deployment uses the profile
DEPLOY=$(kubectl get deployment mount-block -n seccomp-mount -o json 2>/dev/null) || {
  echo "FAIL: deployment mount-block not found in seccomp-mount"
  exit 1
}
SECCOMP=$(echo "$DEPLOY" | python3 -c "
import sys,json
d=json.load(sys.stdin)
sc=d['spec']['template']['spec'].get('securityContext',{}).get('seccompProfile',{})
t=sc.get('type','')
p=sc.get('localhostProfile','')
print(t,p)
")
if ! echo "$SECCOMP" | grep -q "Localhost" || ! echo "$SECCOMP" | grep -q "block-mount.json"; then
  echo "FAIL: deployment mount-block does not use Localhost seccomp profiles/block-mount.json (got: $SECCOMP)"
  exit 1
fi

if [[ "$SECCOMP" != "Localhost profiles/block-mount.json" ]]; then
  echo "FAIL: pod template seccompProfile must be type Localhost with localhostProfile profiles/block-mount.json (got: ${SECCOMP:-none})"
  exit 1
fi

# Rollout finished: all replicas updated and available, no old pods left
ROLLOUT=$(echo "$DEPLOY" | python3 -c "
import sys,json
d=json.load(sys.stdin)
st=d.get('status',{}); want=d['spec'].get('replicas',1)
ok=(st.get('observedGeneration',0)>=d['metadata'].get('generation',0) and st.get('updatedReplicas',0)==want
    and st.get('availableReplicas',0)==want and st.get('replicas',0)==want and not st.get('unavailableReplicas'))
print('ok' if ok else 'not complete')
" 2>/dev/null)
if [[ "$ROLLOUT" != "ok" ]]; then
  echo "FAIL: rollout of deployment mount-block is not complete"
  exit 1
fi

PODS_OK=$(kubectl get pods -n seccomp-mount -l app=mount-block -o json 2>/dev/null | python3 -c "
import sys,json
items=[p for p in json.load(sys.stdin)['items'] if not p['metadata'].get('deletionTimestamp')]
def prof(p):
    sp=(p['spec'].get('securityContext') or {}).get('seccompProfile') or {}
    return sp.get('type'), sp.get('localhostProfile')
print('ok' if items and all(prof(p)==('Localhost','profiles/block-mount.json') and p['status'].get('phase')=='Running' for p in items) else 'no')
" 2>/dev/null)
if [[ "$PODS_OK" != "ok" ]]; then
  echo "FAIL: not all running mount-block pods use the seccomp profile profiles/block-mount.json"
  exit 1
fi

# Check deployment is available
READY=$(echo "$DEPLOY" | python3 -c "
import sys,json
d=json.load(sys.stdin)
print(d['status'].get('readyReplicas',0))
")
if [[ "$READY" -lt 1 ]]; then
  echo "FAIL: deployment mount-block has no ready replicas"
  exit 1
fi

# Check copy
if [[ ! -f /opt/cks2-seccomp/block-mount.json ]]; then
  echo "FAIL: /opt/cks2-seccomp/block-mount.json not found"
  exit 1
fi

COPY_SAME=$(python3 -c "
import json
a=json.load(open('/var/lib/kubelet/seccomp/profiles/block-mount.json'))
b=json.load(open('/opt/cks2-seccomp/block-mount.json'))
print('ok' if a==b else 'differs')
" 2>/dev/null)
if [[ "$COPY_SAME" != "ok" ]]; then
  echo "FAIL: /opt/cks2-seccomp/block-mount.json is not a copy of the profile in /var/lib/kubelet/seccomp/profiles"
  exit 1
fi

echo "PASS: block-mount.json blocks mount+umount2; deployment mount-block uses it and is ready"
