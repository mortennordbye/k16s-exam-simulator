#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=hardening

D=$(kubectl -n $NS get deployment sec-app -o json 2>/dev/null)
PODS=$(kubectl -n $NS get pods -l app=sec-app -o json 2>/dev/null)
# The one pod that is not being deleted.
POD=$(python3 -c '
import sys, json
p = [p for p in json.loads(sys.argv[1])["items"] if not p["metadata"].get("deletionTimestamp")]
print(p[0]["metadata"]["name"] if len(p) == 1 else "")
' "$PODS" 2>/dev/null)
ROLLED=no
python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status", {})
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("readyReplicas") == 1 and s.get("updatedReplicas") == 1 and s.get("replicas") == 1
' "$D" 2>/dev/null && ROLLED=yes
ID_APP=$(kubectl -n $NS exec "${POD:-none}" -c app -- sh -c 'echo "$(id -u) $(id -g)"' 2>/dev/null)
ID_LOG=$(kubectl -n $NS exec "${POD:-none}" -c log-agent -- sh -c 'echo "$(id -u) $(id -g)"' 2>/dev/null)
STATUS_APP=$(kubectl -n $NS exec "${POD:-none}" -c app -- cat /proc/1/status 2>/dev/null)

# Python: the container "app" of the Deployment.
APP_PY='
import sys, json
d = json.loads(sys.argv[1])
spec = d["spec"]["template"]["spec"]
c = [c for c in spec["containers"] if c["name"] == "app"][0]
sc = c.get("securityContext") or {}
'

# The task asks for the pod security context, so the fields must be there.
if ! python3 -c "$APP_PY"'
psc = spec.get("securityContext") or {}
assert psc.get("runAsUser") == 1000 and psc.get("runAsGroup") == 3000
' "$D" 2>/dev/null; then
  echo "FAIL: the pod security context of deployment sec-app must set runAsUser 1000 and runAsGroup 3000"
  exit 1
fi

if ! python3 -c '
import sys
assert sys.argv[1] == "yes"
assert sys.argv[2].strip() == "1000 3000" and sys.argv[3].strip() == "1000 3000"
' "$ROLLED" "$ID_APP" "$ID_LOG" 2>/dev/null; then
  echo "FAIL: deployment sec-app must be rolled out and both containers app and log-agent must run as uid 1000, gid 3000"
  exit 1
fi

if ! python3 -c "$APP_PY"'
assert sc.get("allowPrivilegeEscalation") is False
st = dict(l.split(":", 1) for l in sys.argv[2].splitlines() if ":" in l)
assert st["NoNewPrivs"].strip() == "1"
' "$D" "$STATUS_APP" 2>/dev/null; then
  echo "FAIL: container app must set allowPrivilegeEscalation false (the running process must have NoNewPrivs 1)"
  exit 1
fi

# NET_ADMIN is capability 12, SYS_TIME is 25. A non-root process has an empty effective set,
# so the live check reads the bounding set.
if ! python3 -c "$APP_PY"'
add = {str(x).upper().replace("CAP_", "", 1) for x in ((sc.get("capabilities") or {}).get("add") or [])}
assert {"NET_ADMIN", "SYS_TIME"} <= add
assert not sc.get("privileged")
st = dict(l.split(":", 1) for l in sys.argv[2].splitlines() if ":" in l)
bnd = int(st["CapBnd"].strip(), 16)
assert bnd & (1 << 12) and bnd & (1 << 25)
' "$D" "$STATUS_APP" 2>/dev/null; then
  echo "FAIL: container app must add the capabilities NET_ADMIN and SYS_TIME"
  exit 1
fi

# Guard: containers, images and commands stay the same.
if ! python3 -c "$APP_PY"'
got = sorted((x["name"], x["image"], x.get("command")) for x in spec["containers"])
assert got == [("app", "busybox:1.37", ["sleep", "infinity"]), ("log-agent", "busybox:1.37", ["sleep", "infinity"])]
' "$D" 2>/dev/null; then
  echo "FAIL: deployment sec-app must keep containers app and log-agent with their images and commands"
  exit 1
fi

echo "PASS: sec-app runs as 1000:3000, app has no privilege escalation and adds NET_ADMIN and SYS_TIME"
