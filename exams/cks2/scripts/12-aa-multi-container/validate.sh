#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

# aa_rule FILE DENY(0|1) PATH PERMS: the profile FILE has a rule for PATH whose
# permissions include every letter of PERMS (deny rule when DENY=1).
aa_rule() {
  python3 - "$@" <<'PY' 2>/dev/null
import sys, re
f, deny, path, need = sys.argv[1:5]
pat = r'^\s*(audit\s+)?' + (r'deny\s+' if deny == '1' else r'(allow\s+)?') + r'(owner\s+)?(file\s+)?"?' + re.escape(path) + r'"?\s+([a-zA-Z]+)\s*,'
for line in open(f):
    m = re.match(pat, line)
    if m and all(c in m.group(m.lastindex) for c in need):
        sys.exit(0)
sys.exit(1)
PY
}
# ctr_ok POD_JSON CONTAINER IMAGE: prints "ok" when the container exists with
# that image and runs "sleep 3600" (directly or through sh -c).
ctr_ok() {
  echo "$1" | python3 -c "
import sys, json, re
d = json.load(sys.stdin)
for c in d['spec'].get('containers', []):
    if c.get('name') != sys.argv[1]:
        continue
    if c.get('image') != sys.argv[2]:
        print('image ' + str(c.get('image'))); sys.exit(0)
    cmd = ' '.join((c.get('command') or []) + (c.get('args') or []))
    if re.fullmatch(r'((/bin/)?sh -c )?(/bin/)?sleep 3600', cmd):
        print('ok')
    else:
        print('command: ' + cmd)
    sys.exit(0)
print('missing')
" "$2" "$3" 2>/dev/null
}

POD=$(kubectl get pod multi-aa -n apparmor-multi -o json 2>/dev/null) || {
  echo "FAIL: pod multi-aa not found in namespace apparmor-multi"
  exit 1
}

PHASE=$(echo "$POD" | python3 -c "import sys,json; print(json.load(sys.stdin)['status'].get('phase',''))")
if [[ "$PHASE" != "Running" ]]; then
  echo "FAIL: pod multi-aa is not Running (phase: $PHASE)"
  exit 1
fi

NODE=$(echo "$POD" | python3 -c "import sys,json; print(json.load(sys.stdin)['spec'].get('nodeName',''))")
if [[ "$NODE" != "controlplane" ]]; then
  echo "FAIL: pod multi-aa is not on controlplane (nodeName: $NODE)"
  exit 1
fi

CTR_COUNT=$(echo "$POD" | python3 -c "import sys,json; print(len(json.load(sys.stdin)['spec']['containers']))")
if [[ "$CTR_COUNT" -lt 2 ]]; then
  echo "FAIL: pod multi-aa should have 2 containers (found: $CTR_COUNT)"
  exit 1
fi

if [[ -z "$CTR_COUNT" || "$CTR_COUNT" -gt 2 ]]; then
  echo "FAIL: pod multi-aa should have exactly 2 containers (found: $CTR_COUNT)"
  exit 1
fi

C1_CTR=$(ctr_ok "$POD" c1 busybox:latest)
if [[ "$C1_CTR" != "ok" ]]; then
  echo "FAIL: container c1 needs image busybox:latest and command sleep 3600 (got: ${C1_CTR:-none})"
  exit 1
fi

C2_CTR=$(ctr_ok "$POD" c2 busybox:latest)
if [[ "$C2_CTR" != "ok" ]]; then
  echo "FAIL: container c2 needs image busybox:latest and command sleep 3600 (got: ${C2_CTR:-none})"
  exit 1
fi

C1_CUR=$(kubectl -n apparmor-multi exec multi-aa -c c1 -- cat /proc/1/attr/current 2>/dev/null || true)
if [[ "$C1_CUR" != k8s-readonly* ]]; then
  echo "FAIL: container c1 does not run under AppArmor profile k8s-readonly (got: ${C1_CUR:-none})"
  exit 1
fi

C2_CUR=$(kubectl -n apparmor-multi exec multi-aa -c c2 -- cat /proc/1/attr/current 2>/dev/null || true)
if [[ "$C2_CUR" != k8s-tmpwrite* ]]; then
  echo "FAIL: container c2 does not run under AppArmor profile k8s-tmpwrite (got: ${C2_CUR:-none})"
  exit 1
fi

# Behaviour: c1 cannot write /tmp, c2 can write /tmp but not /etc.
C1_TMP=$(kubectl -n apparmor-multi exec multi-aa -c c1 -- sh -c 'touch /tmp/k16s-c1 2>/dev/null && echo yes || echo no' 2>/dev/null || true)
C2_TMP=$(kubectl -n apparmor-multi exec multi-aa -c c2 -- sh -c 'touch /tmp/k16s-c2 2>/dev/null && echo yes || echo no' 2>/dev/null || true)
C2_ETC=$(kubectl -n apparmor-multi exec multi-aa -c c2 -- sh -c 'touch /etc/k16s-c2 2>/dev/null && echo yes || echo no' 2>/dev/null || true)
if [[ "$C1_TMP" != "no" || "$C2_TMP" != "yes" || "$C2_ETC" != "no" ]]; then
  echo "FAIL: write test: c1 /tmp must fail, c2 /tmp must work, c2 /etc must fail (got c1-tmp=${C1_TMP:-?} c2-tmp=${C2_TMP:-?} c2-etc=${C2_ETC:-?})"
  exit 1
fi

check_profile() {
  local ctr="$1"
  local profile="$2"
  echo "$POD" | python3 -c "
import sys,json
d=json.load(sys.stdin)
ctr_name='$ctr'
profile='$profile'
# Check annotation
for k,v in d['metadata'].get('annotations',{}).items():
    if ctr_name in k and 'apparmor' in k.lower() and profile in v:
        print('ok'); sys.exit(0)
# Check native per-container
for c in d['spec'].get('containers',[]):
    if c['name']==ctr_name:
        lp=c.get('securityContext',{}).get('appArmorProfile',{}).get('localhostProfile','')
        if lp==profile:
            print('ok'); sys.exit(0)
print('missing')
"
}

C1=$(check_profile c1 k8s-readonly)
if [[ "$C1" != "ok" ]]; then
  echo "FAIL: container c1 does not have AppArmor profile k8s-readonly"
  exit 1
fi

C2=$(check_profile c2 k8s-tmpwrite)
if [[ "$C2" != "ok" ]]; then
  echo "FAIL: container c2 does not have AppArmor profile k8s-tmpwrite"
  exit 1
fi

if [[ ! -f /opt/cks2-apparmor/multi-aa.yaml ]]; then
  echo "FAIL: /opt/cks2-apparmor/multi-aa.yaml not found"
  exit 1
fi

if ! k16s_saved_matches /opt/cks2-apparmor/multi-aa.yaml pod multi-aa apparmor-multi; then
  echo "FAIL: /opt/cks2-apparmor/multi-aa.yaml does not match the live pod multi-aa"
  exit 1
fi

echo "PASS: pod multi-aa has c1:k8s-readonly and c2:k8s-tmpwrite; running on controlplane"
