#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=reports
ERRLINE='ERROR: cannot read config file /etc/app/config.yaml: no such file'

if ! python3 -c '
import sys
lines = [l.strip() for l in open("/opt/course/10/error.txt") if l.strip()]
assert lines == [sys.argv[1]]
' "$ERRLINE" 2>/dev/null; then
  echo "FAIL: /opt/course/10/error.txt must hold exactly the error line from the container log"
  exit 1
fi

D=$(kubectl -n $NS get deployment report-api -o json 2>/dev/null)
PODS=$(kubectl -n $NS get pods -l app=report-api -o json 2>/dev/null)
# The one pod that is not being deleted.
POD=$(python3 -c '
import sys, json
p = [p for p in json.loads(sys.argv[1])["items"] if not p["metadata"].get("deletionTimestamp")]
print(p[0]["metadata"]["name"] if len(p) == 1 else "")
' "$PODS" 2>/dev/null)
LOGS=$(kubectl -n $NS logs "${POD:-none}" -c app 2>/dev/null)
FILE=$(kubectl -n $NS exec "${POD:-none}" -c app -- cat /etc/app/config.yaml 2>/dev/null)
CM=$(kubectl -n $NS get configmap app-config -o json 2>/dev/null)
if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status", {})
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("readyReplicas") == 1 and s.get("updatedReplicas") == 1 and s.get("replicas") == 1
pod = [p for p in json.loads(sys.argv[2])["items"] if p["metadata"]["name"] == sys.argv[3]][0]
cs = [c for c in pod["status"]["containerStatuses"] if c["name"] == "app"][0]
assert cs["ready"] and "running" in cs["state"] and cs["restartCount"] == 0
assert "config loaded from /etc/app/config.yaml" in sys.argv[4]
assert sys.argv[5].strip() == json.loads(sys.argv[6])["data"]["config.yaml"].strip()
' "$D" "$PODS" "$POD" "$LOGS" "$FILE" "$CM" 2>/dev/null; then
  echo "FAIL: deployment report-api must run 1 ready pod without restarts that reads /etc/app/config.yaml from ConfigMap app-config"
  exit 1
fi

# Guard: the container command stays the same.
if ! python3 -c '
import sys, json
want = """echo "report-api 1.4.2 starting"
if [ ! -f /etc/app/config.yaml ]; then
  echo "ERROR: cannot read config file /etc/app/config.yaml: no such file"
  exit 1
fi
echo "config loaded from /etc/app/config.yaml"
exec sleep infinity"""
d = json.loads(sys.argv[1])
c = [c for c in d["spec"]["template"]["spec"]["containers"] if c["name"] == "app"][0]
assert c["image"] == "busybox:1.37"
assert c.get("command") == ["sh", "-c"]
args = c.get("args") or []
assert len(args) == 1
assert [l.rstrip() for l in args[0].strip().splitlines()] == want.splitlines()
' "$D" 2>/dev/null; then
  echo "FAIL: the command, args and image of container app must not change"
  exit 1
fi

# Guard: the ConfigMap keeps its data and the Deployment still mounts it.
if ! python3 -c '
import sys, json
cm = json.loads(sys.argv[2])
assert cm["data"] == {"config.yaml": "report:\n  format: pdf\n  retentionDays: 30\n"}
d = json.loads(sys.argv[1])
spec = d["spec"]["template"]["spec"]
def uses_cm(v):
    if (v.get("configMap") or {}).get("name") == "app-config":
        return True
    srcs = (v.get("projected") or {}).get("sources") or []
    return any((s.get("configMap") or {}).get("name") == "app-config" for s in srcs)
vols = [v["name"] for v in spec.get("volumes") or [] if uses_cm(v)]
c = [c for c in spec["containers"] if c["name"] == "app"][0]
assert any(m["name"] in vols for m in c.get("volumeMounts") or [])
' "$D" "$CM" 2>/dev/null; then
  echo "FAIL: ConfigMap app-config must keep its data and stay mounted in container app"
  exit 1
fi

echo "PASS: error line saved and report-api runs with its config file"
