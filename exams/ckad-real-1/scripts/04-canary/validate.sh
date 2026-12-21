#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=webfront

V1=$(kubectl -n $NS get deployment frontend-v1 -o json 2>/dev/null)
[[ -n "$V1" ]] || V1='{}'
V2=$(kubectl -n $NS get deployment frontend-v2 -o json 2>/dev/null)
[[ -n "$V2" ]] || V2='{}'
P=$(kubectl -n $NS get pods -l app=frontend -o json 2>/dev/null)
[[ -n "$P" ]] || P='{"items":[]}'

if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1])
sel = d["spec"]["selector"]
def match(labels):
    for k, v in (sel.get("matchLabels") or {}).items():
        if labels.get(k) != v:
            return False
    for e in sel.get("matchExpressions") or []:
        k, op, vals = e["key"], e["operator"], e.get("values") or []
        if op == "In" and labels.get(k) not in vals: return False
        if op == "NotIn" and k in labels and labels[k] in vals: return False
        if op == "Exists" and k not in labels: return False
        if op == "DoesNotExist" and k in labels: return False
    return True
t = d["spec"]["template"]
lb = t["metadata"].get("labels") or {}
assert lb.get("app") == "frontend" and lb.get("version") == "v2"
assert match(lb) and not match({"app": "frontend", "version": "v1"})
spec = t["spec"]
vols = {v["name"] for v in spec.get("volumes") or [] if (v.get("configMap") or {}).get("name") == "frontend-v2"}
mounts = {m["name"] for c in spec["containers"] for m in c.get("volumeMounts") or [] if m["mountPath"].rstrip("/") == "/usr/share/nginx/html"}
assert vols & mounts
' "$V2" 2>/dev/null; then
  echo "FAIL: deployment frontend-v2 needs pod labels app=frontend and version=v2, a selector that does not select v1 pods, and the page from ConfigMap frontend-v2"
  exit 1
fi

if ! python3 -c '
import sys, json
def counts(d):
    s = d.get("status") or {}
    n = d["spec"]["replicas"]
    assert s.get("readyReplicas") == s.get("updatedReplicas") == s.get("replicas") == n
    return n
a = counts(json.loads(sys.argv[1])); b = counts(json.loads(sys.argv[2]))
assert b > 0 and a == 4 * b and a + b <= 10
pods = [p for p in json.loads(sys.argv[3])["items"] if not p["metadata"].get("deletionTimestamp")]
assert len(pods) == a + b
' "$V1" "$V2" "$P" 2>/dev/null; then
  echo "FAIL: frontend-v1 and frontend-v2 must run ready replicas in a 4:1 split (8 and 2) with at most 10 pods in total"
  exit 1
fi

S=$(kubectl -n $NS get service frontend -o json 2>/dev/null)
[[ -n "$S" ]] || S='{}'
if ! python3 -c '
import sys, json
s = json.loads(sys.argv[1])["spec"]
assert json.dumps({k: s.get(k) for k in ("selector", "ports", "type")}, sort_keys=True) == open(sys.argv[2]).read().strip()
' "$S" /var/lib/k16s-ckad/4-svc.json 2>/dev/null; then
  echo "FAIL: service frontend was changed or deleted"
  exit 1
fi

# Traffic through the Service: count ready endpoints, then send up to 60 requests to the ClusterIP.
EPS=$(kubectl -n $NS get endpointslices -l kubernetes.io/service-name=frontend -o json 2>/dev/null)
[[ -n "$EPS" ]] || EPS='{"items":[]}'
IP=$(kubectl -n $NS get service frontend -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
BODIES=""
MISS=0
if [[ -n "$IP" ]]; then
  for _ in $(seq 60); do
    b=$(curl -s --connect-timeout 1 --max-time 2 "http://$IP/" 2>/dev/null)
    BODIES+="$b "
    # Stop early: both versions seen, or the Service does not answer (the grader has 60 s in total).
    [[ " $BODIES " == *" v1 "* && " $BODIES " == *" v2 "* ]] && break
    [[ -z "$b" ]] && MISS=$((MISS + 1))
    [[ $MISS -ge 3 ]] && break
  done
fi
if ! python3 -c '
import sys, json
ready = sum(1 for s in json.loads(sys.argv[1])["items"] for e in s.get("endpoints") or []
            if (e.get("conditions") or {}).get("ready"))
p = sum(1 for p in json.loads(sys.argv[2])["items"] if not p["metadata"].get("deletionTimestamp"))
assert ready == p and 0 < ready <= 10
words = sys.argv[3].split()
assert "v1" in words and "v2" in words
' "$EPS" "$P" "$BODIES" 2>/dev/null; then
  echo "FAIL: service frontend must have a ready endpoint for each frontend pod (at most 10) and answer with both v1 and v2"
  exit 1
fi

echo "PASS: service frontend sends about 20 % of the requests to frontend-v2 with at most 10 pods"
