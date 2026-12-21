#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=telemetry

TOP=$(cat /opt/course/10/top-pod.txt 2>/dev/null)
BUSY=$(cat /var/lib/k16s-ckad/m2-10-busy 2>/dev/null)
if ! python3 -c '
import sys
got = sys.argv[1].strip()
if got.startswith("pod/"):
    got = got[4:]
assert sys.argv[2] and got == sys.argv[2].strip()
' "$TOP" "$BUSY" 2>/dev/null; then
  echo "FAIL: /opt/course/10/top-pod.txt must hold only the name of the pod in namespace telemetry with the highest CPU use"
  exit 1
fi

# The audit log as it is now. The file was written earlier, so it may have fewer lines.
LOG=$(kubectl -n $NS logs multi -c audit 2>/dev/null)
# Python: the lines of the file (a leading timestamp from --timestamps is allowed) and of the log.
PY_LOG='
import sys, re
def lines(t):
    return [re.sub(r"^\d{4}-\d\d-\d\dT\S+ ", "", l.rstrip()) for l in t.splitlines() if l.strip()]
try:
    f = lines(open("/opt/course/10/audit.log").read())
except OSError:
    f = []
log = lines(sys.argv[1])
'

if ! python3 -c "$PY_LOG"'
assert len(log) >= 3
for l in log[:3]:
    assert l in f
' "$LOG" 2>/dev/null; then
  echo "FAIL: /opt/course/10/audit.log must hold the logs of container audit of pod multi"
  exit 1
fi

if ! python3 -c "$PY_LOG"'
assert f
assert all(l in log for l in f)
assert not any(l.startswith("app:") for l in f)
' "$LOG" 2>/dev/null; then
  echo "FAIL: /opt/course/10/audit.log must hold only lines from container audit, no lines from container app"
  exit 1
fi

echo "PASS: the busiest pod is found and the audit logs of pod multi are saved"
