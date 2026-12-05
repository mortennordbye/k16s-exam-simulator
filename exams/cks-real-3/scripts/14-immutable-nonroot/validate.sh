#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
IMG=nginxinc/nginx-unprivileged:1.27-alpine
D=$(kubectl -n checkout get deployment cart-api -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
py() { python3 -c "import sys,json; d=json.loads(sys.argv[1]); t=d.get('spec',{}).get('template',{}).get('spec',{}); c=t['containers'][0]; sc=c.get('securityContext') or {}; $1" "$D" >/dev/null 2>&1; }
POD=$(kubectl -n checkout get pods -l app=cart-api -o json 2>/dev/null | python3 -c '
import sys, json
for p in json.load(sys.stdin)["items"]:
    if p["status"].get("phase") == "Running" and not p["metadata"].get("deletionTimestamp"):
        print(p["metadata"]["name"]); break' 2>/dev/null)
run() { [[ -n "$POD" ]] && kubectl -n checkout exec "$POD" -- "$@" 2>/dev/null; }

if ! py "s=d['status']; assert c['image']=='$IMG' and s.get('readyReplicas')==2 and s.get('updatedReplicas')==2 and s.get('replicas')==2"; then
  echo "FAIL: deployment cart-api does not have 2 ready, up-to-date replicas with image $IMG"
  exit 1
fi

U=$(run id -u); G=$(run id -g)
if [[ "$U" != "20001" || "$G" != "20001" ]]; then
  echo "FAIL: the cart-api container does not run as user 20001 and group 20001 (got uid=${U:-?} gid=${G:-?})"
  exit 1
fi

ROOTMNT=$(run cat /proc/mounts | awk '$2=="/"{print $4}' | tail -1)
if ! py "assert sc.get('readOnlyRootFilesystem') is True" || [[ "$ROOTMNT" != ro* ]]; then
  echo "FAIL: the root filesystem of the cart-api container is not read-only"
  exit 1
fi

if ! py "assert sc.get('allowPrivilegeEscalation') is False"; then
  echo "FAIL: privilege escalation is still allowed in the cart-api container"
  exit 1
fi

if ! py "assert 'ALL' in [x.upper() for x in (sc.get('capabilities') or {}).get('drop') or []]"; then
  echo "FAIL: the cart-api container does not drop all capabilities"
  exit 1
fi

if ! py "
ed={v['name'] for v in t.get('volumes',[]) if 'emptyDir' in v}
m={x['mountPath'].rstrip('/'):x['name'] for x in c.get('volumeMounts',[]) if not x.get('subPath')}
paths=['/tmp','/var/cache/nginx']
assert all(m.get(p) in ed for p in paths) and len({m[p] for p in paths})==2" || ! run touch /tmp/k16s-probe; then
  echo "FAIL: /tmp and /var/cache/nginx must each be an own emptyDir volume, and /tmp must be writable"
  exit 1
fi

echo "PASS: cart-api runs as 20001:20001 with a read-only root filesystem, no capabilities and emptyDir write paths"
