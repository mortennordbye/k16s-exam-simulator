#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=slowstart

# Python: the container "app" of a pod spec. The probe command may be the plain form or sh -c.
APP_PY='
import sys, json
def app(spec):
    return [c for c in spec["containers"] if c["name"] == "app"][0]
def cat_healthy(p):
    cmd = (p.get("exec") or {}).get("command") or []
    return cmd == ["cat", "/tmp/healthy"] or (len(cmd) == 3 and cmd[:2] in (["sh", "-c"], ["/bin/sh", "-c"]) and cmd[2].strip() == "cat /tmp/healthy")
'
# Python: the rollout is done and the one pod of the Deployment has the startup probe, is ready and never restarted.
LIVE_PY="$APP_PY"'
d = json.loads(sys.argv[1]); s = d.get("status", {})
assert app(d["spec"]["template"]["spec"]).get("startupProbe")
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("readyReplicas") == 1 and s.get("updatedReplicas") == 1 and s.get("replicas") == 1
pods = [p for p in json.loads(sys.argv[2])["items"] if not p["metadata"].get("deletionTimestamp")]
assert len(pods) == 1
p = pods[0]
assert app(p["spec"]).get("startupProbe")
cs = [c for c in p["status"]["containerStatuses"] if c["name"] == "app"][0]
assert cs["ready"] and cs.get("started") and "running" in cs["state"] and cs["restartCount"] == 0
'

D=$(kubectl -n $NS get deployment legacy-app -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'

if ! python3 -c "$APP_PY"'
sp = app(json.loads(sys.argv[1])["spec"]["template"]["spec"])["startupProbe"]
assert cat_healthy(sp)
assert sp.get("periodSeconds") == 10 and sp.get("failureThreshold") == 12
' "$D" 2>/dev/null; then
  echo "FAIL: container app needs a startup probe exec cat /tmp/healthy with periodSeconds 10 and failureThreshold 12"
  exit 1
fi

# The new pod needs about 60 seconds before the startup probe passes: wait while it starts, but only
# when the Deployment has a startup probe at all. Stop at 35 s of script time so validate.sh stays
# well under its 60 s limit.
for _ in $(seq 1 10); do
  [[ $SECONDS -lt 35 ]] || break
  D=$(kubectl -n $NS get deployment legacy-app -o json 2>/dev/null)
  [[ -n "$D" ]] || D='{}'
  PODS=$(kubectl -n $NS get pods -l app=legacy-app -o json 2>/dev/null)
  [[ -n "$PODS" ]] || PODS='{"items": []}'
  python3 -c "$LIVE_PY" "$D" "$PODS" 2>/dev/null && break
  python3 -c "$APP_PY"'
assert app(json.loads(sys.argv[1])["spec"]["template"]["spec"]).get("startupProbe")
' "$D" 2>/dev/null || break
  sleep 5
done
if ! python3 -c "$LIVE_PY" "$D" "$PODS" 2>/dev/null; then
  echo "FAIL: deployment legacy-app must be rolled out with the startup probe, and its pod must be ready with 0 restarts"
  exit 1
fi

# Guard: the liveness probe stays as it was.
if ! python3 -c "$APP_PY"'
lp = app(json.loads(sys.argv[1])["spec"]["template"]["spec"])["livenessProbe"]
assert cat_healthy(lp)
assert lp.get("periodSeconds") == 5 and lp.get("failureThreshold") == 3
assert lp.get("initialDelaySeconds", 0) == 0 and lp.get("timeoutSeconds", 1) == 1 and lp.get("successThreshold", 1) == 1
' "$D" 2>/dev/null; then
  echo "FAIL: the liveness probe of container app must not change (exec cat /tmp/healthy, periodSeconds 5, failureThreshold 3, no initial delay)"
  exit 1
fi

# Guard: image, command and args stay the same.
if ! python3 -c "$APP_PY"'
want = """echo "legacy-app: loading data, this takes about 60 seconds"
sleep 60
touch /tmp/healthy
echo "legacy-app: ready"
exec sleep infinity"""
c = app(json.loads(sys.argv[1])["spec"]["template"]["spec"])
assert c["image"] == "busybox:1.37" and c.get("command") == ["sh", "-c"]
args = c.get("args") or []
assert len(args) == 1 and [l.rstrip() for l in args[0].strip().splitlines()] == want.splitlines()
' "$D" 2>/dev/null; then
  echo "FAIL: the image, command and args of container app must not change"
  exit 1
fi

echo "PASS: legacy-app has a startup probe, keeps its liveness probe and runs without restarts"
