#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=bootstrap

D=$(kubectl -n $NS get deployment portal -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'

# Shared Python: the plain init container fetch, container nginx and the emptyDir volume names.
PY_POD='
import sys, json, re
img = lambda c: re.sub(r"^(docker\.io/)?(library/)?", "", c["image"])
def parts(spec):
    fetch = [c for c in spec.get("initContainers") or [] if c["name"] == "fetch" and c.get("restartPolicy") != "Always"]
    nginx = [c for c in spec.get("containers") or [] if c["name"] == "nginx"]
    empty = {v["name"] for v in spec.get("volumes") or [] if "emptyDir" in v}
    return (fetch[0] if fetch else None), (nginx[0] if nginx else None), empty
def mounts(c):
    return {m["name"]: m["mountPath"].rstrip("/") for m in c.get("volumeMounts") or []}
'

if ! python3 -c "$PY_POD"'
fetch, nginx, empty = parts(json.loads(sys.argv[1])["spec"]["template"]["spec"])
assert fetch is not None and img(fetch) == "busybox:1.37"
cmd = " ".join((fetch.get("command") or []) + (fetch.get("args") or []))
assert "portal ready" in cmd and "index.html" in cmd
' "$D" 2>/dev/null; then
  echo "FAIL: deployment portal needs an init container fetch (busybox:1.37, not a native sidecar) that writes portal ready to index.html"
  exit 1
fi

if ! python3 -c "$PY_POD"'
fetch, nginx, empty = parts(json.loads(sys.argv[1])["spec"]["template"]["spec"])
assert "site" in empty
assert "site" in mounts(fetch)
assert mounts(nginx).get("site") == "/usr/share/nginx/html"
' "$D" 2>/dev/null; then
  echo "FAIL: emptyDir volume site must be mounted in init container fetch and at /usr/share/nginx/html in container nginx"
  exit 1
fi

if ! python3 -c "$PY_POD"'
fetch, nginx, empty = parts(json.loads(sys.argv[1])["spec"]["template"]["spec"])
assert img(nginx) == open(sys.argv[2]).read().strip()
' "$D" /var/lib/k16s-ckad/m2-3-image 2>/dev/null; then
  echo "FAIL: the image of container nginx was changed"
  exit 1
fi

# Wait while a rollout runs (no wait when the template has no init container fetch). Stop at 35 s of
# script time so validate.sh stays well under its 60 s limit.
POD=""
for _ in $(seq 20); do
  [[ $SECONDS -lt 35 ]] || break
  D=$(kubectl -n $NS get deployment portal -o json 2>/dev/null)
  [[ -n "$D" ]] || D='{}'
  P=$(kubectl -n $NS get pods -l app=portal -o json 2>/dev/null)
  [[ -n "$P" ]] || P='{"items":[]}'
  POD=$(python3 -c "$PY_POD"'
d = json.loads(sys.argv[1]); s = d.get("status") or {}
assert d["spec"]["replicas"] == 1
assert s.get("observedGeneration") == d["metadata"]["generation"]
assert s.get("replicas") == s.get("updatedReplicas") == s.get("readyReplicas") == s.get("availableReplicas") == 1
pods = [p for p in json.loads(sys.argv[2])["items"] if not p["metadata"].get("deletionTimestamp")]
assert len(pods) == 1
p = pods[0]
assert parts(p["spec"])[0] is not None
assert any(c["type"] == "Ready" and c["status"] == "True" for c in p["status"].get("conditions") or [])
ist = [c for c in p["status"].get("initContainerStatuses") or [] if c["name"] == "fetch"]
assert ist and (ist[0]["state"].get("terminated") or {}).get("exitCode") == 0
print(p["status"]["podIP"])
' "$D" "$P" 2>/dev/null)
  [[ -n "$POD" ]] && break
  python3 -c "$PY_POD"'
assert parts(json.loads(sys.argv[1])["spec"]["template"]["spec"])[0] is not None
' "$D" 2>/dev/null || break
  sleep 2
done
if [[ -z "$POD" ]]; then
  echo "FAIL: deployment portal must run 1 ready, up-to-date pod whose init container fetch ended with exit code 0 (rollout not done)"
  exit 1
fi

BODY=$(curl -s --connect-timeout 2 --max-time 4 "http://$POD/" 2>/dev/null)
if ! grep -q 'portal ready' <<< "$BODY"; then
  echo "FAIL: curl http://<pod-ip>:80/ of the portal pod does not return portal ready"
  exit 1
fi

echo "PASS: init container fetch writes portal ready into volume site, which nginx serves"
