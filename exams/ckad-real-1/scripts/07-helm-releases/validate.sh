#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=releases

# Releases that are deployed or failed (an uninstalled release with --keep-history is not listed).
LIST=$(helm list -n $NS -o json 2>/dev/null)

OLD_OBJ=$(kubectl -n $NS get deployment/webapp-old service/webapp-old --ignore-not-found -o name 2>/dev/null)
if ! python3 -c '
import sys, json
assert not any(r.get("name") == "webapp-old" for r in json.loads(sys.argv[1]))
assert sys.argv[2].strip() == ""
' "$LIST" "$OLD_OBJ" 2>/dev/null; then
  echo "FAIL: release webapp-old and its Deployment and Service must be gone from namespace releases"
  exit 1
fi

WEB_D=$(kubectl -n $NS get deployment webapp -o json 2>/dev/null)
if ! python3 -c '
import sys, json
r = [r for r in json.loads(sys.argv[1]) if r.get("name") == "webapp"][0]
assert r.get("status") == "deployed" and r.get("chart") == "webapp-0.2.0"
d = json.loads(sys.argv[2])
assert d["metadata"]["labels"].get("helm.sh/chart") == "webapp-0.2.0"
' "$LIST" "$WEB_D" 2>/dev/null; then
  echo "FAIL: release webapp must be upgraded to chart webapp-0.2.0 (status deployed)"
  exit 1
fi

WEB_V=$(helm get values webapp -n $NS --all -o json 2>/dev/null)
if ! python3 -c '
import sys, json
v = json.loads(sys.argv[1])
assert int(v.get("replicaCount")) == 2
d = json.loads(sys.argv[2]); s = d.get("status", {})
assert d["spec"]["replicas"] == 2
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("readyReplicas") == 2 and s.get("updatedReplicas") == 2 and s.get("replicas") == 2
' "$WEB_V" "$WEB_D" 2>/dev/null; then
  echo "FAIL: release webapp must set the value replicaCount=2 and run 2 ready, up-to-date pods"
  exit 1
fi

API_V=$(helm get values api -n $NS --all -o json 2>/dev/null)
API_S=$(kubectl -n $NS get service api -o json 2>/dev/null)
API_D=$(kubectl -n $NS get deployment api -o json 2>/dev/null)
if ! python3 -c '
import sys, json
r = [r for r in json.loads(sys.argv[1]) if r.get("name") == "api"][0]
assert r.get("status") == "deployed" and str(r.get("chart", "")).startswith("webapp-")
v = json.loads(sys.argv[2])
assert v["service"]["type"] == "NodePort"
s = json.loads(sys.argv[3])
assert s["spec"]["type"] == "NodePort"
assert s["metadata"]["labels"].get("app.kubernetes.io/instance") == "api"
d = json.loads(sys.argv[4])
assert (d.get("status", {}).get("readyReplicas") or 0) >= 1
' "$LIST" "$API_V" "$API_S" "$API_D" 2>/dev/null; then
  echo "FAIL: release api of chart webapp must be deployed in namespace releases with the value service.type=NodePort and a ready pod"
  exit 1
fi

# Guard: webapp was upgraded, not uninstalled and installed again.
# Revision 1 of the release must still be the chart 0.1.0 install from the setup.
WEB_H=$(helm history webapp -n $NS --max 1000 -o json 2>/dev/null)
REV1=$(cat /var/lib/k16s-ckad/7-rev1 2>/dev/null)
if ! python3 -c '
import sys, json
h = {int(x["revision"]): x for x in json.loads(sys.argv[1])}
assert h[1]["chart"] == "webapp-0.1.0"
assert sys.argv[2] and h[1]["updated"] == sys.argv[2]
' "$WEB_H" "$REV1" 2>/dev/null; then
  echo "FAIL: release webapp must be upgraded in place; its history must start with revision 1 (chart webapp-0.1.0)"
  exit 1
fi

echo "PASS: webapp-old removed, webapp upgraded to 0.2.0 with 2 replicas, api installed with a NodePort Service"
