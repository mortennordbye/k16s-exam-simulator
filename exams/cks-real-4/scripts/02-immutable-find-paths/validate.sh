#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
D=$(kubectl -n shop get deployment catalog -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
py() { python3 -c "import sys,json; d=json.loads(sys.argv[1]); t=d.get('spec',{}).get('template',{}).get('spec',{}); c=t['containers'][0]; sc=c.get('securityContext') or {}; psc=t.get('securityContext') or {}; $1" "$D" >/dev/null 2>&1; }

if ! py "assert sc.get('readOnlyRootFilesystem') is True and sc.get('allowPrivilegeEscalation') is False"; then
  echo "FAIL: the container must set readOnlyRootFilesystem true and allowPrivilegeEscalation false"
  exit 1
fi

if ! py "
assert sc.get('runAsNonRoot', psc.get('runAsNonRoot')) is True
u = sc.get('runAsUser', psc.get('runAsUser'))
assert u is None or u != 0
assert 'ALL' in ((sc.get('capabilities') or {}).get('drop') or [])"; then
  echo "FAIL: the container must run as non-root (runAsNonRoot true) and drop ALL capabilities"
  exit 1
fi

POD=$(kubectl -n shop get pods -l app=catalog -o json 2>/dev/null | python3 -c '
import sys, json
for p in json.load(sys.stdin)["items"]:
    if p["status"].get("phase") == "Running" and not p["metadata"].get("deletionTimestamp"):
        print(p["metadata"]["name"]); break' 2>/dev/null)
OK=no
if py "s=d['status']; assert c['image']=='nginxinc/nginx-unprivileged:1.27-alpine' and s.get('readyReplicas')==2 and s.get('updatedReplicas')==2 and s.get('replicas')==2 and sc.get('readOnlyRootFilesystem') is True" && [[ -n "$POD" ]]; then
  WEB=$(timeout 15 kubectl -n shop exec "$POD" -- wget -qO- http://127.0.0.1:8080/ 2>/dev/null)
  grep -qi "welcome to nginx" <<< "$WEB" && OK=yes
fi
if [[ "$OK" != "yes" ]]; then
  echo "FAIL: deployment catalog must run 2 ready, up-to-date replicas (original image, read-only root filesystem) and nginx must answer on port 8080"
  exit 1
fi

if [[ -z "$POD" ]] || timeout 15 kubectl -n shop exec "$POD" -- touch /etc/nginx/k16s-probe >/dev/null 2>&1; then
  echo "FAIL: in a running catalog pod the root filesystem is still writable"
  exit 1
fi

echo "PASS: catalog runs with a read-only root filesystem, no privilege escalation, non-root and no capabilities"
