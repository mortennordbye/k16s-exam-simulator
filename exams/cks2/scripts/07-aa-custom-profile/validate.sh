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

PROF=/etc/apparmor.d/k8s-allow-tmp

if [[ ! -f $PROF ]]; then
  echo "FAIL: profile file $PROF not found"
  exit 1
fi

if ! grep -qE '^\s*#?include\s+<abstractions/base>' $PROF 2>/dev/null; then
  echo "FAIL: $PROF does not include <abstractions/base>"
  exit 1
fi

if ! aa_rule $PROF 0 '/tmp/**' rw; then
  echo "FAIL: $PROF has no rule that allows read/write on /tmp/**"
  exit 1
fi

if ! aa_rule $PROF 1 '/etc/**' w; then
  echo "FAIL: $PROF has no deny rule for writes to /etc/**"
  exit 1
fi

# Check profile is loaded
if ! aa-status 2>/dev/null | grep -q "k8s-allow-tmp"; then
  echo "FAIL: AppArmor profile k8s-allow-tmp is not loaded (run apparmor_parser -r -W /etc/apparmor.d/k8s-allow-tmp)"
  exit 1
fi

# Check pod exists and is running
POD=$(kubectl get pod tmp-writer -n apparmor-2 -o json 2>/dev/null) || {
  echo "FAIL: pod tmp-writer not found in namespace apparmor-2"
  exit 1
}
PHASE=$(echo "$POD" | python3 -c "import sys,json; print(json.load(sys.stdin)['status'].get('phase',''))")
if [[ "$PHASE" != "Running" ]]; then
  echo "FAIL: pod tmp-writer is not Running (phase: $PHASE)"
  exit 1
fi

# Check AppArmor applied — accept both annotation and native style
AA_ANNOTATION=$(echo "$POD" | python3 -c "
import sys,json
d=json.load(sys.stdin)
anns=d['metadata'].get('annotations',{})
for k,v in anns.items():
    if 'apparmor' in k.lower() and 'k8s-allow-tmp' in v:
        print('ok'); sys.exit(0)
print('missing')
")
AA_NATIVE=$(echo "$POD" | python3 -c "
import sys,json
d=json.load(sys.stdin)
spec=d['spec']
# pod-level
sc=spec.get('securityContext',{})
if sc.get('appArmorProfile',{}).get('localhostProfile','')=='k8s-allow-tmp':
    print('ok'); sys.exit(0)
# container-level
for c in spec.get('containers',[]):
    if c.get('securityContext',{}).get('appArmorProfile',{}).get('localhostProfile','')=='k8s-allow-tmp':
        print('ok'); sys.exit(0)
print('missing')
" 2>/dev/null || echo "missing")

if [[ "$AA_ANNOTATION" != "ok" && "$AA_NATIVE" != "ok" ]]; then
  echo "FAIL: pod tmp-writer does not have AppArmor profile k8s-allow-tmp applied"
  exit 1
fi

# Check nodeName
NODE=$(echo "$POD" | python3 -c "import sys,json; print(json.load(sys.stdin)['spec'].get('nodeName',''))")
if [[ "$NODE" != "controlplane" ]]; then
  echo "FAIL: pod tmp-writer is not scheduled to controlplane (nodeName: $NODE)"
  exit 1
fi

CTR=$(ctr_ok "$POD" app busybox:latest)
if [[ "$CTR" != "ok" ]]; then
  echo "FAIL: pod tmp-writer needs container app with image busybox:latest and command sleep 3600 (got: ${CTR:-none})"
  exit 1
fi

AA_CUR=$(kubectl -n apparmor-2 exec tmp-writer -c app -- cat /proc/1/attr/current 2>/dev/null || true)
if [[ "$AA_CUR" != k8s-allow-tmp* ]]; then
  echo "FAIL: container app does not run under AppArmor profile k8s-allow-tmp (got: ${AA_CUR:-none})"
  exit 1
fi

TMP_RC=$(kubectl -n apparmor-2 exec tmp-writer -c app -- sh -c 'touch /tmp/k16s-check 2>/dev/null; echo $?; rm -f /tmp/k16s-check' 2>/dev/null || true)
if [[ "$TMP_RC" != "0" ]]; then
  echo "FAIL: container app cannot write to /tmp"
  exit 1
fi

ETC_RC=$(kubectl -n apparmor-2 exec tmp-writer -c app -- sh -c 'touch /etc/k16s-check 2>/dev/null; echo $?; rm -f /etc/k16s-check 2>/dev/null' 2>/dev/null || true)
if [[ -z "$ETC_RC" || "$ETC_RC" == "0" ]]; then
  echo "FAIL: container app can write to /etc (the profile must deny it)"
  exit 1
fi

# Check manifest saved
if [[ ! -f /opt/cks2-apparmor/tmp-writer.yaml ]]; then
  echo "FAIL: /opt/cks2-apparmor/tmp-writer.yaml not found"
  exit 1
fi

if ! k16s_saved_matches /opt/cks2-apparmor/tmp-writer.yaml pod tmp-writer apparmor-2; then
  echo "FAIL: /opt/cks2-apparmor/tmp-writer.yaml does not match the live pod tmp-writer"
  exit 1
fi

if ! grep -qE '^k8s-allow-tmp \(enforce\)' /sys/kernel/security/apparmor/profiles 2>/dev/null; then
  echo "FAIL: AppArmor profile k8s-allow-tmp is not loaded in enforce mode"
  exit 1
fi

echo "PASS: AppArmor profile k8s-allow-tmp loaded; pod tmp-writer running on controlplane with profile applied"
