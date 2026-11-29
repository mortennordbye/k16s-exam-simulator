#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

POD="hardened"
PROFILE="k8s-no-proc-write"
CTR="app"

STATUS=$(kubectl get pod "$POD" -o jsonpath='{.status.phase}' 2>/dev/null)
if [[ "$STATUS" != "Running" ]]; then
  echo "FAIL: pod $POD is not Running (status: ${STATUS:-not found})"
  exit 1
fi

POD_JSON=$(kubectl get pod "$POD" -o json 2>/dev/null)

# Check seccomp RuntimeDefault at pod level
if ! python3 -c "
import sys,json
d=json.load(sys.stdin)
sc=d.get('spec',{}).get('securityContext',{})
sp=sc.get('seccompProfile',{})
assert sp.get('type')=='RuntimeDefault', \
  f'pod-level seccompProfile.type must be RuntimeDefault, got {sp}'
print('ok')
" <<< "$POD_JSON" 2>/dev/null | grep -q ok; then
  echo "FAIL: pod $POD does not have seccompProfile.type=RuntimeDefault at pod level"
  exit 1
fi

# Check AppArmor profile on container app
# (annotation, container securityContext.appArmorProfile, or pod-level appArmorProfile)
if ! python3 -c "
import sys,json
d=json.load(sys.stdin)
profile='$PROFILE'
ctr_name='$CTR'
spec=d.get('spec',{})
c=next(c for c in spec.get('containers',[]) if c.get('name')==ctr_name)
eff=(c.get('securityContext') or {}).get('appArmorProfile')
ann=(d.get('metadata',{}).get('annotations') or {}).get('container.apparmor.security.beta.kubernetes.io/'+ctr_name)
if not eff and ann:
  eff={'type':'Localhost','localhostProfile':ann[len('localhost/'):]} if ann.startswith('localhost/') else {'type':ann}
if not eff:
  eff=(spec.get('securityContext') or {}).get('appArmorProfile') or {}
assert eff.get('type')=='Localhost' and eff.get('localhostProfile')==profile
print('ok')
" <<< "$POD_JSON" 2>/dev/null | grep -q ok; then
  echo "FAIL: pod $POD does not have AppArmor profile $PROFILE on container $CTR"
  exit 1
fi

# Container app must use image nginx:alpine
if ! python3 -c "
import sys,json,re
d=json.load(sys.stdin)
c=next(c for c in d['spec']['containers'] if c.get('name')=='$CTR')
img=re.sub(r'^(docker\.io/)?(library/)?','',c.get('image',''))
assert img=='nginx:alpine', img
print('ok')
" <<< "$POD_JSON" 2>/dev/null | grep -q ok; then
  echo "FAIL: pod $POD needs a container named $CTR with image nginx:alpine"
  exit 1
fi

# Pod pinned to controlplane
if [[ "$(kubectl get pod "$POD" -o jsonpath='{.spec.nodeName}' 2>/dev/null)" != "controlplane" ]]; then
  echo "FAIL: pod $POD is not on node controlplane (nodeName: controlplane)"
  exit 1
fi

if [[ ! -f /opt/cks-security/hardened.yaml ]]; then
  echo "FAIL: pod manifest not saved to /opt/cks-security/hardened.yaml"
  exit 1
fi

if ! k16s_saved_matches /opt/cks-security/hardened.yaml pod "$POD" default; then
  echo "FAIL: /opt/cks-security/hardened.yaml does not match the live Pod $POD"
  exit 1
fi

echo "PASS: pod hardened is running with AppArmor k8s-no-proc-write and seccomp RuntimeDefault"
