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

PROF=/etc/apparmor.d/k8s-read-hosts

if [[ ! -f $PROF ]]; then
  echo "FAIL: profile file $PROF not found"
  exit 1
fi

if ! grep -qE '^\s*#?include\s+<abstractions/base>' $PROF 2>/dev/null; then
  echo "FAIL: $PROF does not include <abstractions/base>"
  exit 1
fi

if ! aa_rule $PROF 0 '/etc/hosts' r; then
  echo "FAIL: $PROF has no rule that allows read on /etc/hosts"
  exit 1
fi

if ! aa_rule $PROF 1 '/proc/sys/**' w; then
  echo "FAIL: $PROF has no deny rule for writes to /proc/sys/**"
  exit 1
fi

if ! grep -qE '^k8s-read-hosts \(enforce\)' /sys/kernel/security/apparmor/profiles 2>/dev/null; then
  echo "FAIL: AppArmor profile k8s-read-hosts is not loaded in enforce mode"
  exit 1
fi

if ! aa-status 2>/dev/null | grep -q "k8s-read-hosts"; then
  echo "FAIL: AppArmor profile k8s-read-hosts is not loaded"
  exit 1
fi

POD=$(kubectl get pod hosts-check -n apparmor-hosts -o json 2>/dev/null) || {
  echo "FAIL: pod hosts-check not found in namespace apparmor-hosts"
  exit 1
}

PHASE=$(echo "$POD" | python3 -c "import sys,json; print(json.load(sys.stdin)['status'].get('phase',''))")
if [[ "$PHASE" != "Running" ]]; then
  echo "FAIL: pod hosts-check is not Running (phase: $PHASE)"
  exit 1
fi

NODE=$(echo "$POD" | python3 -c "import sys,json; print(json.load(sys.stdin)['spec'].get('nodeName',''))")
if [[ "$NODE" != "controlplane" ]]; then
  echo "FAIL: pod hosts-check is not on controlplane (nodeName: $NODE)"
  exit 1
fi

AA_ANNOTATION=$(echo "$POD" | python3 -c "
import sys,json
d=json.load(sys.stdin)
for k,v in d['metadata'].get('annotations',{}).items():
    if 'apparmor' in k.lower() and 'k8s-read-hosts' in v:
        print('ok'); sys.exit(0)
print('missing')
")
AA_NATIVE=$(echo "$POD" | python3 -c "
import sys,json
d=json.load(sys.stdin)
for c in d['spec'].get('containers',[]):
    if c.get('securityContext',{}).get('appArmorProfile',{}).get('localhostProfile','')=='k8s-read-hosts':
        print('ok'); sys.exit(0)
sc=d['spec'].get('securityContext',{})
if sc.get('appArmorProfile',{}).get('localhostProfile','')=='k8s-read-hosts':
    print('ok'); sys.exit(0)
print('missing')
" 2>/dev/null || echo "missing")

if [[ "$AA_ANNOTATION" != "ok" && "$AA_NATIVE" != "ok" ]]; then
  echo "FAIL: pod hosts-check does not have AppArmor profile k8s-read-hosts applied"
  exit 1
fi

CTR=$(ctr_ok "$POD" app busybox:latest)
if [[ "$CTR" != "ok" ]]; then
  echo "FAIL: pod hosts-check needs container app with image busybox:latest and command sleep 3600 (got: ${CTR:-none})"
  exit 1
fi

AA_CUR=$(kubectl -n apparmor-hosts exec hosts-check -c app -- cat /proc/1/attr/current 2>/dev/null || true)
if [[ "$AA_CUR" != k8s-read-hosts* ]]; then
  echo "FAIL: container app does not run under AppArmor profile k8s-read-hosts (got: ${AA_CUR:-none})"
  exit 1
fi

if ! kubectl -n apparmor-hosts exec hosts-check -c app -- cat /etc/hosts >/dev/null 2>&1; then
  echo "FAIL: container app cannot read /etc/hosts"
  exit 1
fi

if [[ ! -f /opt/cks2-apparmor/hosts-check.yaml ]]; then
  echo "FAIL: /opt/cks2-apparmor/hosts-check.yaml not found"
  exit 1
fi

if ! k16s_saved_matches /opt/cks2-apparmor/hosts-check.yaml pod hosts-check apparmor-hosts; then
  echo "FAIL: /opt/cks2-apparmor/hosts-check.yaml does not match the live pod hosts-check"
  exit 1
fi

echo "PASS: AppArmor profile k8s-read-hosts loaded; pod hosts-check running on controlplane with profile applied"
