#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf

APISERVER_ARGS=$(ps -eo args | grep -E '^kube-apiserver ' | head -1 | tr ' ' '\n')
api_arg() { echo "$APISERVER_ARGS" | grep -E "^--$1=" | tail -1 | cut -d= -f2-; }

POLICY=/etc/kubernetes/logging/audit-policy.yaml
LOG=/var/log/kube-audit/apiserver.log
TAG="probe$RANDOM$RANDOM"
READY=no
kubectl get --raw=/readyz >/dev/null 2>&1 && READY=yes

if [[ "$READY" != "yes" ]] || [[ "$(api_arg audit-policy-file)" != "$POLICY" ]]; then
  echo "FAIL: kube-apiserver is not ready or does not use the audit policy $POLICY"
  exit 1
fi

if [[ "$(api_arg audit-log-path)" != "$LOG" || "$(api_arg audit-log-maxbackup)" != "3" ||
      "$(api_arg audit-log-maxage)" != "7" || "$(api_arg audit-log-maxsize)" != "50" ]]; then
  echo "FAIL: kube-apiserver must write the audit log to $LOG and keep 3 old files, for 7 days, rotated at 50 MB"
  exit 1
fi

# Send probe requests, then read what the audit log recorded for them.
START=$(date -u +%Y-%m-%dT%H:%M:%S.%6NZ)
if [[ "$READY" == "yes" ]]; then
  kubectl -n kube-system create configmap "c-$TAG" --from-literal=k=v --dry-run=server -o name >/dev/null 2>&1
  kubectl -n kube-system get configmaps -o name >/dev/null 2>&1
  kubectl -n default create configmap "c2-$TAG" --from-literal=k=v --dry-run=server -o name >/dev/null 2>&1
  kubectl -n default get configmaps -o name >/dev/null 2>&1
  kubectl -n default get pods -o name >/dev/null 2>&1
  kubectl -n default get events -o name >/dev/null 2>&1
  kubectl -n kube-system get events -o name >/dev/null 2>&1
  PODX=$(kubectl -n kube-system get pods -l k8s-app=kube-dns -o name 2>/dev/null | head -1)
  if [[ -n "$PODX" ]]; then
    timeout 15 kubectl -n kube-system exec "$PODX" -- /coredns -version >/dev/null 2>&1
  fi
  sleep 3
fi
# Read the log and its newest rotated copy (a rotation can happen during the probes).
EVENTS=$(python3 - "$LOG" "$START" <<'PY' 2>/dev/null
import sys, json, glob, os
log, start = sys.argv[1], sys.argv[2]
base = os.path.splitext(log)[0]
files = sorted(glob.glob(base + "-*"), key=os.path.getmtime)[-1:] + [log]
out = {}
for f in files:
    try:
        lines = open(f).read().splitlines()[-30000:]
    except Exception:
        continue
    for l in lines:
        try:
            e = json.loads(l)
        except Exception:
            continue
        if e.get("requestReceivedTimestamp", "") < start:
            continue
        if (e.get("user") or {}).get("username") != "kubernetes-admin":
            continue
        ref = e.get("objectRef") or {}
        key = ref.get("namespace", "") + "/" + ref.get("resource", "")
        if ref.get("subresource"):
            key += "/" + ref["subresource"]
        out.setdefault(key, []).append([e.get("level"), e.get("stage"), e.get("verb")])
print(json.dumps(out))
PY
)
[[ -n "$EVENTS" ]] || EVENTS='{}'
ev() { python3 -c "import sys,json; d=json.loads(sys.argv[1]); $1" "$EVENTS" >/dev/null 2>&1; }

if ! ev "e=d.get('kube-system/configmaps',[]); assert e and all(x[0]=='Request' for x in e) and {'create','list'} <= {x[2] for x in e}"; then
  echo "FAIL: create and list requests on configmaps in namespace kube-system were not logged at level Request"
  exit 1
fi

if ! ev "assert d and not d.get('default/configmaps')"; then
  echo "FAIL: requests on configmaps in namespace default are logged: only configmaps in kube-system may be logged"
  exit 1
fi

if ! ev "e=d.get('kube-system/pods/exec',[]); assert e and all(x[0]=='Metadata' for x in e) and not d.get('default/pods') and not d.get('kube-system/pods')"; then
  echo "FAIL: an exec into a pod was not logged at level Metadata, or other pod requests (get, list) are logged"
  exit 1
fi

if ! ev "assert d and not any(k.endswith('/events') for k in d) and not any(x[1]=='RequestReceived' for v in d.values() for x in v)"; then
  echo "FAIL: requests on events are logged, or events in stage RequestReceived are in the log"
  exit 1
fi

echo "PASS: audit logging is enabled with the required policy rules and log rotation"
