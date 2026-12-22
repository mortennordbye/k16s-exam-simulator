#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=bluegreen
UIDS=/var/lib/k16s-ckad/m2-5-uids

BLUE=$(kubectl -n $NS get deployment shop-blue -o json 2>/dev/null)
[[ -n "$BLUE" ]] || BLUE='{}'
GREEN=$(kubectl -n $NS get deployment shop-green -o json 2>/dev/null)
[[ -n "$GREEN" ]] || GREEN='{}'
S=$(kubectl -n $NS get service shop -o json 2>/dev/null)
[[ -n "$S" ]] || S='{}'
P=$(kubectl -n $NS get pods -l app=shop -o json 2>/dev/null)
[[ -n "$P" ]] || P='{"items":[]}'

if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status") or {}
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
assert lb.get("app") == "shop" and lb.get("color") == "green"
assert match(lb) and not match({"app": "shop", "color": "blue"})
spec = t["spec"]
vols = {v["name"] for v in spec.get("volumes") or [] if (v.get("configMap") or {}).get("name") == "shop-green"}
# The whole directory, or only index.html with subPath. The curl check below proves the content.
mounts = {m["name"] for c in spec["containers"] for m in c.get("volumeMounts") or []
          if m["mountPath"].rstrip("/") == "/usr/share/nginx/html"
          or (m["mountPath"] == "/usr/share/nginx/html/index.html" and m.get("subPath"))}
assert vols & mounts
assert d["spec"]["replicas"] == 3
assert s.get("observedGeneration") == d["metadata"]["generation"]
assert s.get("replicas") == s.get("updatedReplicas") == s.get("readyReplicas") == s.get("availableReplicas") == 3
' "$GREEN" 2>/dev/null; then
  echo "FAIL: deployment shop-green needs 3 ready replicas with pod labels app=shop and color=green, a selector that does not select blue pods, and the page from ConfigMap shop-green"
  exit 1
fi

if ! python3 -c '
import sys, json
s = json.loads(sys.argv[1])
uid = open(sys.argv[2]).read().split()[1]
assert s["metadata"]["uid"] == uid
sel = s["spec"].get("selector") or {}
assert sel.get("app") == "shop" and sel.get("color") == "green"
' "$S" "$UIDS" 2>/dev/null; then
  echo "FAIL: service shop (not deleted) must select the pods with the labels app=shop and color=green"
  exit 1
fi

# Traffic through the Service: all ready endpoints are green pods, then 10 requests to the ClusterIP.
EPS=$(kubectl -n $NS get endpointslices -l kubernetes.io/service-name=shop -o json 2>/dev/null)
[[ -n "$EPS" ]] || EPS='{"items":[]}'
IP=$(kubectl -n $NS get service shop -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
BODIES=""
if [[ -n "$IP" ]]; then
  for _ in $(seq 10); do
    b=$(curl -s --connect-timeout 1 --max-time 2 "http://$IP/" 2>/dev/null)
    BODIES+="${b:-none} "
  done
fi
if ! python3 -c '
import sys, json
green = {p["status"].get("podIP") for p in json.loads(sys.argv[2])["items"]
         if (p["metadata"].get("labels") or {}).get("color") == "green" and not p["metadata"].get("deletionTimestamp")}
ready = [a for s in json.loads(sys.argv[1])["items"] for e in s.get("endpoints") or []
         if (e.get("conditions") or {}).get("ready") for a in e.get("addresses") or []]
assert len(ready) == 3 and set(ready) <= green
words = sys.argv[3].split()
assert len(words) == 10 and set(words) == {"green"}
' "$EPS" "$P" "$BODIES" 2>/dev/null; then
  echo "FAIL: service shop must have 3 ready endpoints, all shop-green pods, and answer only with green"
  exit 1
fi

if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status") or {}
uid = open(sys.argv[3]).read().split()[0]
assert d["metadata"]["uid"] == uid
assert d["spec"]["replicas"] == 0 and not s.get("replicas")
blue = [p for p in json.loads(sys.argv[2])["items"]
        if (p["metadata"].get("labels") or {}).get("color") == "blue" and not p["metadata"].get("deletionTimestamp")]
assert not blue
' "$BLUE" "$P" "$UIDS" 2>/dev/null; then
  echo "FAIL: deployment shop-blue must still exist (not deleted) with 0 replicas and no pods"
  exit 1
fi

echo "PASS: service shop sends all traffic to shop-green, shop-blue is scaled to 0"
