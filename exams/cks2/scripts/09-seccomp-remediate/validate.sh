#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

# Check pod no-seccomp is running with RuntimeDefault
POD=$(kubectl get pod no-seccomp -n seccomp-audit -o json 2>/dev/null) || {
  echo "FAIL: pod no-seccomp not found in namespace seccomp-audit"
  exit 1
}

# Effective profile of each container: its own seccompProfile, else the pod-level one.
SECCOMP_TYPE=$(echo "$POD" | python3 -c "
import sys,json
d=json.load(sys.stdin)
pt=(d['spec'].get('securityContext') or {}).get('seccompProfile',{}).get('type','')
ts=set(((c.get('securityContext') or {}).get('seccompProfile') or {}).get('type') or pt for c in d['spec'].get('containers',[]))
print(','.join(sorted(ts)))
" 2>/dev/null)
if [[ "$SECCOMP_TYPE" != "RuntimeDefault" ]]; then
  echo "FAIL: pod no-seccomp seccompProfile is not RuntimeDefault (got: $SECCOMP_TYPE)"
  exit 1
fi

PHASE=$(echo "$POD" | python3 -c "import sys,json; print(json.load(sys.stdin)['status'].get('phase',''))")
if [[ "$PHASE" != "Running" ]]; then
  echo "FAIL: pod no-seccomp is not Running (phase: $PHASE)"
  exit 1
fi

POD_INFO=$(echo "$POD" | python3 -c "
import sys,json
d=json.load(sys.stdin)
print(d['spec'].get('nodeName','') or 'none', ','.join(c.get('image','') for c in d['spec'].get('containers',[])) or 'none')
" 2>/dev/null)
read -r POD_NODE POD_IMAGES <<< "${POD_INFO:-none none}"

if [[ "$POD_NODE" != "controlplane" ]]; then
  echo "FAIL: pod no-seccomp does not have nodeName controlplane (got: $POD_NODE)"
  exit 1
fi

if [[ "$POD_IMAGES" != "nginx:alpine" ]]; then
  echo "FAIL: pod no-seccomp image is not nginx:alpine (got: $POD_IMAGES)"
  exit 1
fi

# Check audit file exists and is non-empty
if [[ ! -s /opt/cks2-seccomp/pods-without-seccomp.txt ]]; then
  echo "FAIL: /opt/cks2-seccomp/pods-without-seccomp.txt is missing or empty"
  exit 1
fi

AUDIT=/opt/cks2-seccomp/pods-without-seccomp.txt

if ! grep -qxE '[[:space:]]*seccomp-audit/no-seccomp[[:space:]]*' "$AUDIT" 2>/dev/null; then
  echo "FAIL: $AUDIT does not list seccomp-audit/no-seccomp (do the audit before you replace the pod)"
  exit 1
fi

if [[ ! -s "$AUDIT" ]] || grep -vE '^[[:space:]]*$' "$AUDIT" | grep -qvxE '[[:space:]]*[a-z0-9.-]+/[a-z0-9.-]+[[:space:]]*'; then
  echo "FAIL: $AUDIT has lines that are not in the format namespace/podname"
  exit 1
fi

# Pods that existed when the file was written are compared with the list.
# Pods created later, and the replaced no-seccomp pod, do not count.
AUDIT_CMP=$(kubectl get pods -A -o json 2>/dev/null | python3 -c "
import sys, json, os
from datetime import datetime, timezone
f = sys.argv[1]
mtime = os.path.getmtime(f)
listed = set(l.strip() for l in open(f) if l.strip())
missing, wrong = [], []
for p in json.load(sys.stdin)['items']:
    md = p['metadata']
    key = md['namespace'] + '/' + md['name']
    created = datetime.strptime(md['creationTimestamp'], '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=timezone.utc).timestamp()
    if created > mtime or key == 'seccomp-audit/no-seccomp':
        continue
    spec = p['spec']
    pt = ((spec.get('securityContext') or {}).get('seccompProfile') or {}).get('type', '')
    cts = [((c.get('securityContext') or {}).get('seccompProfile') or {}).get('type', '') for c in spec.get('containers', [])]
    if pt == 'Unconfined' or (pt == '' and not any(cts)):
        if key not in listed:
            missing.append(key)
    elif pt in ('RuntimeDefault', 'Localhost') and key in listed:
        wrong.append(key)
print('missing=' + ','.join(missing))
print('wrong=' + ','.join(wrong))
" "$AUDIT" 2>/dev/null)

if [[ -z "$AUDIT_CMP" ]] || ! grep -qx 'missing=' <<< "$AUDIT_CMP"; then
  echo "FAIL: $AUDIT misses pods without a seccomp profile ($(grep '^missing=' <<< "$AUDIT_CMP"))"
  exit 1
fi

if [[ -z "$AUDIT_CMP" ]] || ! grep -qx 'wrong=' <<< "$AUDIT_CMP"; then
  echo "FAIL: $AUDIT lists pods that have a seccomp profile ($(grep '^wrong=' <<< "$AUDIT_CMP"))"
  exit 1
fi

# Check saved YAML exists and references RuntimeDefault
if [[ ! -f /opt/cks2-seccomp/no-seccomp.yaml ]]; then
  echo "FAIL: /opt/cks2-seccomp/no-seccomp.yaml not found"
  exit 1
fi
if ! grep -q "RuntimeDefault" /opt/cks2-seccomp/no-seccomp.yaml; then
  echo "FAIL: /opt/cks2-seccomp/no-seccomp.yaml does not contain RuntimeDefault"
  exit 1
fi

if ! k16s_saved_matches /opt/cks2-seccomp/no-seccomp.yaml pod no-seccomp seccomp-audit; then
  echo "FAIL: /opt/cks2-seccomp/no-seccomp.yaml does not match the live pod no-seccomp"
  exit 1
fi

echo "PASS: no-seccomp pod replaced with RuntimeDefault; audit file saved; YAML saved"
