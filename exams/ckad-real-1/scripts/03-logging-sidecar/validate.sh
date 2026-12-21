#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=ledger

D=$(kubectl -n $NS get deployment ledger-api -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'

# Shared Python: containers app and log-shipper (classic container or native sidecar) and the emptyDir volume names.
PY_POD='
import sys, json, re
def parts(spec):
    app = [c for c in spec.get("containers") or [] if c["name"] == "app"][0]
    ship = [c for c in spec.get("containers") or [] if c["name"] == "log-shipper"]
    ship += [c for c in spec.get("initContainers") or [] if c["name"] == "log-shipper" and c.get("restartPolicy") == "Always"]
    empty = {v["name"] for v in spec.get("volumes") or [] if "emptyDir" in v}
    return app, (ship[0] if ship else None), empty
def mounted(c, path):
    return {m["name"] for m in c.get("volumeMounts") or [] if m["mountPath"].rstrip("/") == path}
'

if ! python3 -c "$PY_POD"'
app, ship, empty = parts(json.loads(sys.argv[1])["spec"]["template"]["spec"])
assert mounted(app, "/var/log/app") & empty
' "$D" 2>/dev/null; then
  echo "FAIL: container app of deployment ledger-api must mount an emptyDir volume at /var/log/app"
  exit 1
fi

if ! python3 -c "$PY_POD"'
app, ship, empty = parts(json.loads(sys.argv[1])["spec"]["template"]["spec"])
assert ship is not None
assert re.sub(r"^(docker\.io/)?(library/)?", "", ship["image"]) == "busybox:1.37"
cmd = " ".join((ship.get("command") or []) + (ship.get("args") or []))
assert "tail" in cmd and "/var/log/app/app.log" in cmd
shared = mounted(app, "/var/log/app") & empty
assert {m["name"] for m in ship.get("volumeMounts") or []} & shared
' "$D" 2>/dev/null; then
  echo "FAIL: deployment ledger-api needs a sidecar log-shipper (busybox:1.37, tail -F /var/log/app/app.log) that mounts the same emptyDir volume as app"
  exit 1
fi

if ! python3 -c "$PY_POD"'
app, ship, empty = parts(json.loads(sys.argv[1])["spec"]["template"]["spec"])
orig = json.load(open(sys.argv[2]))
assert {k: app.get(k) for k in ("image", "command", "args")} == orig
' "$D" /var/lib/k16s-ckad/3-app.json 2>/dev/null; then
  echo "FAIL: the image or the command of container app was changed"
  exit 1
fi

P=$(kubectl -n $NS get pods -l app=ledger-api -o json 2>/dev/null)
[[ -n "$P" ]] || P='{"items":[]}'
POD=$(python3 -c "$PY_POD"'
d = json.loads(sys.argv[1]); s = d.get("status") or {}
assert d["spec"]["replicas"] == 2
assert s.get("observedGeneration") == d["metadata"]["generation"]
assert s.get("replicas") == s.get("updatedReplicas") == s.get("readyReplicas") == s.get("availableReplicas") == 2
pods = [p for p in json.loads(sys.argv[2])["items"] if not p["metadata"].get("deletionTimestamp")]
assert len(pods) == 2
for p in pods:
    assert parts(p["spec"])[1] is not None
    assert any(c["type"] == "Ready" and c["status"] == "True" for c in p["status"].get("conditions") or [])
print(pods[0]["metadata"]["name"])
' "$D" "$P" 2>/dev/null)
if [[ -z "$POD" ]]; then
  echo "FAIL: deployment ledger-api must run 2 ready, up-to-date replicas with the sidecar log-shipper (rollout not done)"
  exit 1
fi

LOGS=$(timeout 20 kubectl -n $NS logs "$POD" -c log-shipper --tail=20 2>/dev/null)
if ! grep -q 'ledger entry' <<< "$LOGS"; then
  echo "FAIL: kubectl logs of container log-shipper does not show the lines from /var/log/app/app.log"
  exit 1
fi

echo "PASS: ledger-api shares an emptyDir between app and the sidecar log-shipper, which shows the app log"
