#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=nightly

CJ=$(kubectl -n $NS get cronjob report -o json 2>/dev/null)
[[ -n "$CJ" ]] || CJ='{}'
J=$(kubectl -n $NS get job report-manual -o json 2>/dev/null)
[[ -n "$J" ]] || J='{}'

# Shared Python: the container of a pod template, its image without docker.io/library/ and its command line.
PY_CONT='
import sys, json, re
def cont(tpl):
    cs = tpl["spec"]["containers"]
    assert len(cs) == 1
    c = cs[0]
    img = re.sub(r"^(docker\.io/)?(library/)?", "", c["image"])
    cmd = " ".join((c.get("command") or []) + (c.get("args") or []))
    return img, cmd
'

if ! python3 -c '
import sys, json
s = json.loads(sys.argv[1])["spec"]["schedule"].split()
assert len(s) == 5 and s[1:] == ["*"] * 4
assert s[0] in ("*/30", "0,30", "30,0", "0-59/30", "0/30")
' "$CJ" 2>/dev/null; then
  echo "FAIL: CronJob report in namespace nightly must exist and run every 30 minutes (for example */30 * * * *)"
  exit 1
fi

if ! python3 -c "$PY_CONT"'
img, cmd = cont(json.loads(sys.argv[1])["spec"]["jobTemplate"]["spec"]["template"])
assert img == "busybox:1.37"
assert re.search(r"(^|[\s;/&|(`\x27\"])date($|[\s;&|)`\x27\"])", cmd)
' "$CJ" 2>/dev/null; then
  echo "FAIL: the container of CronJob report must use image busybox:1.37 and run the command date"
  exit 1
fi

if ! python3 -c '
import sys, json
s = json.loads(sys.argv[1])["spec"]
assert s.get("successfulJobsHistoryLimit") == 3 and s.get("failedJobsHistoryLimit") == 1
' "$CJ" 2>/dev/null; then
  echo "FAIL: CronJob report must keep 3 successful and 1 failed Job (successfulJobsHistoryLimit, failedJobsHistoryLimit)"
  exit 1
fi

if ! python3 -c '
import sys, json
s = json.loads(sys.argv[1])["spec"]["jobTemplate"]["spec"]
assert s.get("activeDeadlineSeconds") == 40 and s.get("backoffLimit") == 2
' "$CJ" 2>/dev/null; then
  echo "FAIL: the Jobs of CronJob report must have activeDeadlineSeconds 40 and backoffLimit 2"
  exit 1
fi

# Created from the CronJob: kubectl create job --from sets the annotation and an owner reference.
# A copied Job template (same container, deadline and backoff limit) is also fine.
if ! python3 -c "$PY_CONT"'
cj = json.loads(sys.argv[1]); j = json.loads(sys.argv[2])
md = j["metadata"]
ann = (md.get("annotations") or {}).get("cronjob.kubernetes.io/instantiate") == "manual"
own = any(o.get("kind") == "CronJob" and o.get("name") == "report" for o in md.get("ownerReferences") or [])
js = j["spec"]
same = cont(js["template"]) == cont(cj["spec"]["jobTemplate"]["spec"]["template"]) \
    and js.get("activeDeadlineSeconds") == 40 and js.get("backoffLimit") == 2
assert ann or own or same
' "$CJ" "$J" 2>/dev/null; then
  echo "FAIL: Job report-manual must exist and be created from CronJob report"
  exit 1
fi

LOGS=$(kubectl -n $NS logs job/report-manual 2>/dev/null)
if ! python3 -c '
import sys, json, re
j = json.loads(sys.argv[1])
conds = (j.get("status") or {}).get("conditions") or []
assert any(c["type"] == "Complete" and c["status"] == "True" for c in conds)
assert re.search(r"\b20[0-9][0-9]\b", sys.argv[2])
' "$J" "$LOGS" 2>/dev/null; then
  echo "FAIL: Job report-manual did not complete, or its logs do not show the date"
  exit 1
fi

echo "PASS: CronJob report runs every 30 minutes with the right limits, and Job report-manual from it completed"
