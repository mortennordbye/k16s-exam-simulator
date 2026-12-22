#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=batch-jobs

J=$(kubectl -n $NS get job checksum -o json 2>/dev/null)
[[ -n "$J" ]] || J='{}'
# The Job runs about 10 s. Give a running Job up to 30 s more.
if [[ "$J" != '{}' ]]; then
  for _ in $(seq 15); do
    python3 -c '
import sys, json
conds = (json.loads(sys.argv[1]).get("status") or {}).get("conditions") or []
assert any(c["type"] in ("Complete", "Failed") and c["status"] == "True" for c in conds)
' "$J" 2>/dev/null && break
    sleep 2
    J=$(kubectl -n $NS get job checksum -o json 2>/dev/null)
    [[ -n "$J" ]] || { J='{}'; break; }
  done
fi
P=$(kubectl -n $NS get pods -l job-name=checksum -o json 2>/dev/null)
[[ -n "$P" ]] || P='{"items":[]}'

if ! python3 -c '
import sys, json, re
t = json.loads(sys.argv[1])["spec"]["template"]["spec"]
cs = t["containers"]
assert len(cs) == 1
assert re.sub(r"^(docker\.io/)?(library/)?", "", cs[0]["image"]) == "busybox:1.37"
cmd = " ".join((cs[0].get("command") or []) + (cs[0].get("args") or []))
assert "echo checksum ok" in cmd and re.search(r"sleep\s+2\b", cmd)
' "$J" 2>/dev/null; then
  echo "FAIL: Job checksum in namespace batch-jobs must exist with image busybox:1.37 and the command sh -c \"echo checksum ok; sleep 2\""
  exit 1
fi

if ! python3 -c '
import sys, json
s = json.loads(sys.argv[1])["spec"]
assert s.get("completions") == 6 and s.get("parallelism") == 2 and s.get("backoffLimit") == 3
' "$J" 2>/dev/null; then
  echo "FAIL: Job checksum must have completions 6, parallelism 2 and backoffLimit 3"
  exit 1
fi

if ! python3 -c '
import sys, json
assert json.loads(sys.argv[1])["spec"].get("ttlSecondsAfterFinished") == 86400
' "$J" 2>/dev/null; then
  echo "FAIL: Job checksum must be deleted automatically 86400 seconds after it finishes (ttlSecondsAfterFinished)"
  exit 1
fi

LOGS=$(timeout 20 kubectl -n $NS logs job/checksum 2>/dev/null)
if ! python3 -c '
import sys, json, re
j = json.loads(sys.argv[1]); st = j.get("status") or {}
conds = st.get("conditions") or []
assert any(c["type"] == "Complete" and c["status"] == "True" for c in conds)
assert st.get("succeeded") == 6
ok = [p for p in json.loads(sys.argv[2])["items"]
      if p["status"].get("phase") == "Succeeded"
      and re.sub(r"^(docker\.io/)?(library/)?", "", p["spec"]["containers"][0]["image"]) == "busybox:1.37"]
assert len(ok) >= 6
assert "checksum ok" in sys.argv[3]
' "$J" "$P" "$LOGS" 2>/dev/null; then
  echo "FAIL: Job checksum did not complete with 6 succeeded pods (busybox:1.37) that print checksum ok"
  exit 1
fi

echo "PASS: Job checksum completed 6 pods, 2 at a time, with backoffLimit 3 and a TTL of 86400 seconds"
