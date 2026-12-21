#!/usr/bin/env bash
set -o pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=locked
IMAGE=nginxinc/nginx-unprivileged:1.27-alpine

D=$(kubectl -n $NS get deployment edge -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
# py 'asserts': t = pod template spec, c = container edge, sc / psc = container / pod securityContext.
py() { python3 -c '
import sys, json
d = json.loads(sys.argv[1]); t = d["spec"]["template"]["spec"]
c = [x for x in t["containers"] if x["name"] == "edge"][0]
sc = c.get("securityContext") or {}; psc = t.get("securityContext") or {}
'"$1" "$D" "${@:2}" >/dev/null 2>&1; }

if ! py '
assert sc.get("readOnlyRootFilesystem") is True and sc.get("allowPrivilegeEscalation") is False'; then
  echo "FAIL: container edge must set readOnlyRootFilesystem true and allowPrivilegeEscalation false"
  exit 1
fi

if ! py '
assert sc.get("runAsNonRoot", psc.get("runAsNonRoot")) is True
u = sc.get("runAsUser", psc.get("runAsUser"))
assert u is None or u != 0
assert "ALL" in ((sc.get("capabilities") or {}).get("drop") or [])'; then
  echo "FAIL: container edge must run as non-root (runAsNonRoot true) and drop ALL capabilities"
  exit 1
fi

# Ready pods of the current template (read-only root filesystem in their spec). Wait for a running rollout
# (bounded: about 20 s).
ready_pods() {
  kubectl -n $NS get pods -l app=edge -o json 2>/dev/null | python3 -c '
import sys, json
for p in json.load(sys.stdin)["items"]:
    if p["metadata"].get("deletionTimestamp"):
        continue
    c = [x for x in p["spec"]["containers"] if x["name"] == "edge"]
    if not c or (c[0].get("securityContext") or {}).get("readOnlyRootFilesystem") is not True:
        continue
    if any(x["type"] == "Ready" and x["status"] == "True" for x in p["status"].get("conditions") or []):
        print(p["metadata"]["name"])' 2>/dev/null
}
ROLLED=no
for _ in 1 2 3 4 5 6 7; do
  D=$(kubectl -n $NS get deployment edge -o json 2>/dev/null)
  [[ -n "$D" ]] || D='{}'
  if py '
s = d.get("status") or {}
assert c["image"] == "'"$IMAGE"'" and sc.get("readOnlyRootFilesystem") is True
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("replicas") == 2 and s.get("updatedReplicas") == 2 and s.get("readyReplicas") == 2'; then
    ROLLED=yes
    break
  fi
  # Not changed at all: no need to wait.
  py 'assert sc.get("readOnlyRootFilesystem") is True' || break
  sleep 3
done
PODS=$(ready_pods)
SERVED=0
for p in $PODS; do
  WEB=$(timeout 15 kubectl -n $NS exec "$p" -c edge -- wget -qO- -T 3 http://127.0.0.1:8080/ 2>/dev/null)
  grep -qi 'welcome to nginx' <<< "$WEB" && SERVED=$((SERVED + 1))
done
if [[ "$ROLLED" != "yes" || "$SERVED" -lt 2 ]]; then
  echo "FAIL: deployment edge must run 2 ready, up-to-date replicas with a read-only root filesystem, and nginx must answer on port 8080 in each"
  exit 1
fi

POD=$(head -n1 <<< "$PODS")
OUT=""
if [[ -n "$POD" ]]; then
  OUT=$(timeout 15 kubectl -n $NS exec "$POD" -c edge -- touch /etc/nginx/k16s-probe 2>&1; echo "rc=$?")
fi
if ! grep -qi 'read-only file system' <<< "$OUT" || grep -q 'rc=0$' <<< "$OUT"; then
  echo "FAIL: in a running edge pod a write to the root filesystem (/etc/nginx) must fail with Read-only file system"
  exit 1
fi

if ! py '
assert [x["image"] for x in t["containers"]] == ["'"$IMAGE"'"]'; then
  echo "FAIL: deployment edge must keep its one container with image $IMAGE"
  exit 1
fi

echo "PASS: edge runs non-root with a read-only root filesystem, no privilege escalation and no capabilities, and serves on 8080"
