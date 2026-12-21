#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=archive
F=/opt/course/11/archive.yaml

# The file: all three objects, each in the newest stable API version, and the API server accepts it.
kubectl apply --dry-run=server -f $F >/dev/null 2>&1 && DRY_OK=yes || DRY_OK=no
if ! python3 -c '
import sys, yaml
want = {("Deployment", "archiver"): "apps/v1", ("CronJob", "archive-rotate"): "batch/v1",
        ("HorizontalPodAutoscaler", "archiver"): "autoscaling/v2"}
seen = {}
for d in yaml.safe_load_all(open(sys.argv[1])):
    if isinstance(d, dict):
        seen[(d.get("kind"), (d.get("metadata") or {}).get("name"))] = d.get("apiVersion")
for k, v in want.items():
    assert seen.get(k) == v, k
assert sys.argv[2] == "yes"
' "$F" "$DRY_OK" 2>/dev/null; then
  echo "FAIL: $F must hold all three objects in the newest stable API versions and pass kubectl apply --dry-run=server"
  exit 1
fi

CJ=$(kubectl -n $NS get cronjob archive-rotate -o json 2>/dev/null)
[[ -n "$CJ" ]] || CJ='{}'
CJ_SAVED=no; k16s_saved_matches $F cronjob archive-rotate $NS 2>/dev/null && CJ_SAVED=yes
if ! python3 -c '
import sys, json
s = json.loads(sys.argv[1])["spec"]
assert s["schedule"] == "0 3 * * *" and s["concurrencyPolicy"] == "Forbid"
assert s["successfulJobsHistoryLimit"] == 2 and s["failedJobsHistoryLimit"] == 1
j = s["jobTemplate"]["spec"]
assert j["backoffLimit"] == 2
c = j["template"]["spec"]["containers"][0]
assert c["name"] == "rotate" and c["image"] == "busybox:1.37"
assert c["command"] == ["sh", "-c", "echo rotating archives; sleep 5"]
assert sys.argv[2] == "yes"
' "$CJ" "$CJ_SAVED" 2>/dev/null; then
  echo "FAIL: cronjob archive-rotate must run in namespace archive with the values from $F, applied from the file"
  exit 1
fi

HPA=$(kubectl -n $NS get horizontalpodautoscalers.v2.autoscaling archiver -o json 2>/dev/null)
[[ -n "$HPA" ]] || HPA='{}'
HPA_SAVED=no; k16s_saved_matches $F horizontalpodautoscaler archiver $NS 2>/dev/null && HPA_SAVED=yes
if ! python3 -c '
import sys, json
s = json.loads(sys.argv[1])["spec"]
t = s["scaleTargetRef"]
assert t["kind"] == "Deployment" and t["name"] == "archiver"
assert s["minReplicas"] == 1 and s["maxReplicas"] == 4
m = s["metrics"]
assert len(m) == 1 and m[0]["type"] == "Resource"
r = m[0]["resource"]
assert r["name"] == "cpu" and r["target"]["type"] == "Utilization" and r["target"]["averageUtilization"] == 70
assert sys.argv[2] == "yes"
' "$HPA" "$HPA_SAVED" 2>/dev/null; then
  echo "FAIL: horizontalpodautoscaler archiver must scale deployment archiver from 1 to 4 at 70% CPU, applied from $F"
  exit 1
fi

# Guard: the Deployment stays as it is in the file.
DEP_SAVED=no; k16s_saved_matches $F deployment archiver $NS 2>/dev/null && DEP_SAVED=yes
if [[ "$DEP_SAVED" != yes ]]; then
  echo "FAIL: deployment archiver must still exist in namespace archive and match $F"
  exit 1
fi

echo "PASS: $F uses batch/v1 and autoscaling/v2, and its objects run in namespace archive"
