#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

# POD_PY: python prelude, pod JSON or YAML object in d. app_ok(d) checks
# container app: image busybox:latest and command sleep 3600 (direct or sh -c).
POD_PY='
import sys, json
def app(d):
    for c in (d.get("spec") or {}).get("containers") or []:
        if c.get("name") == "app":
            return c
    return None
def cmd_ok(c):
    a = [str(x) for x in (c.get("command") or []) + (c.get("args") or [])]
    if len(a) == 3 and a[0] in ("sh", "/bin/sh", "ash", "/bin/ash") and a[1] == "-c":
        a = a[2].split()
    return a == ["sleep", "3600"]
def image_ok(c):
    return c.get("image") in ("busybox:latest", "docker.io/library/busybox:latest", "docker.io/busybox:latest")
def profile(d):
    c = app(d) or {}
    p = (c.get("securityContext") or {}).get("appArmorProfile") or ((d.get("spec") or {}).get("securityContext") or {}).get("appArmorProfile")
    if p:
        return p.get("localhostProfile") if p.get("type") == "Localhost" else p.get("type")
    v = ((d.get("metadata") or {}).get("annotations") or {}).get("container.apparmor.security.beta.kubernetes.io/app", "")
    return v[len("localhost/"):] if v.startswith("localhost/") else v
'

if ! aa-status 2>/dev/null | grep -q "k8s-no-proc-write"; then
  echo "FAIL: AppArmor profile k8s-no-proc-write is not loaded"
  exit 1
fi

POD=$(kubectl get pod proc-guard -n apparmor-3 -o json 2>/dev/null) || {
  echo "FAIL: pod proc-guard not found in namespace apparmor-3"
  exit 1
}

PHASE=$(echo "$POD" | python3 -c "import sys,json; print(json.load(sys.stdin)['status'].get('phase',''))")
if [[ "$PHASE" != "Running" ]]; then
  echo "FAIL: pod proc-guard is not Running (phase: $PHASE)"
  exit 1
fi

NODE=$(echo "$POD" | python3 -c "import sys,json; print(json.load(sys.stdin)['spec'].get('nodeName',''))")
if [[ "$NODE" != "controlplane" ]]; then
  echo "FAIL: pod proc-guard is not on controlplane (nodeName: $NODE)"
  exit 1
fi

AA_ANNOTATION=$(echo "$POD" | python3 -c "
import sys,json
d=json.load(sys.stdin)
anns=d['metadata'].get('annotations',{})
for k,v in anns.items():
    if 'apparmor' in k.lower() and 'k8s-no-proc-write' in v:
        print('ok'); sys.exit(0)
print('missing')
")
AA_NATIVE=$(echo "$POD" | python3 -c "
import sys,json
d=json.load(sys.stdin)
spec=d['spec']
sc=spec.get('securityContext',{})
if sc.get('appArmorProfile',{}).get('localhostProfile','')=='k8s-no-proc-write':
    print('ok'); sys.exit(0)
for c in spec.get('containers',[]):
    if c.get('securityContext',{}).get('appArmorProfile',{}).get('localhostProfile','')=='k8s-no-proc-write':
        print('ok'); sys.exit(0)
print('missing')
" 2>/dev/null || echo "missing")

if [[ "$AA_ANNOTATION" != "ok" && "$AA_NATIVE" != "ok" ]]; then
  echo "FAIL: pod proc-guard does not have AppArmor profile k8s-no-proc-write applied"
  exit 1
fi

if [[ ! -f /opt/cks3-apparmor/proc-guard-annotations.txt ]]; then
  echo "FAIL: /opt/cks3-apparmor/proc-guard-annotations.txt not saved"
  exit 1
fi

if ! grep -q 'apparmor\|k8s-no-proc-write' /opt/cks3-apparmor/proc-guard-annotations.txt; then
  echo "FAIL: proc-guard-annotations.txt does not contain AppArmor annotation content"
  exit 1
fi

R=$(kubectl get pod proc-guard -n apparmor-3 -o json 2>/dev/null | python3 -c "$POD_PY
d = json.load(sys.stdin)
c = app(d)
print('ok' if c and image_ok(c) else 'bad')
" 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: pod proc-guard has no container named app with image busybox:latest"
  exit 1
fi

R=$(kubectl get pod proc-guard -n apparmor-3 -o json 2>/dev/null | python3 -c "$POD_PY
d = json.load(sys.stdin)
c = app(d)
print('ok' if c and cmd_ok(c) else 'bad')
" 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: container app of pod proc-guard does not run the command sleep 3600"
  exit 1
fi

R=$(kubectl get pod proc-guard -n apparmor-3 -o json 2>/dev/null | python3 -c "$POD_PY
d = json.load(sys.stdin)
print('ok' if profile(d) == 'k8s-no-proc-write' else 'bad')
" 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: the AppArmor profile of container app (annotation for app, or appArmorProfile) is not localhost k8s-no-proc-write"
  exit 1
fi

if ! kubectl exec -n apparmor-3 proc-guard -c app -- cat /proc/1/attr/current 2>/dev/null | grep -q '^k8s-no-proc-write (enforce)'; then
  echo "FAIL: container app of pod proc-guard does not run under AppArmor profile k8s-no-proc-write (enforce)"
  exit 1
fi

if ! grep -qF 'container.apparmor.security.beta.kubernetes.io/app' /opt/cks3-apparmor/proc-guard-annotations.txt 2>/dev/null \
   || ! grep -qF 'localhost/k8s-no-proc-write' /opt/cks3-apparmor/proc-guard-annotations.txt 2>/dev/null; then
  echo "FAIL: proc-guard-annotations.txt does not hold the annotation container.apparmor.security.beta.kubernetes.io/app: localhost/k8s-no-proc-write"
  exit 1
fi

echo "PASS: proc-guard running on controlplane with k8s-no-proc-write profile; annotations saved"
