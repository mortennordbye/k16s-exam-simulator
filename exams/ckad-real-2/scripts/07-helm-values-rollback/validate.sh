#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=charts
STATE=/var/lib/k16s-ckad

TXT=$(cat /opt/course/7/release.txt 2>/dev/null)
if ! python3 -c '
import sys
assert sys.argv[1].strip() == "gamma"
' "$TXT" 2>/dev/null; then
  echo "FAIL: /opt/course/7/release.txt must hold the name of the release with message=maintenance"
  exit 1
fi

LIST=$(helm list -n $NS -o json 2>/dev/null)
[[ -n "$LIST" ]] || LIST='[]'
A_V=$(helm get values alpha -n $NS -o json 2>/dev/null)
[[ -n "$A_V" ]] || A_V='{}'
A_H=$(helm history alpha -n $NS --max 1000 -o json 2>/dev/null)
[[ -n "$A_H" ]] || A_H='[]'
A_REV1=$(cat $STATE/m2-7-alpha-rev1 2>/dev/null)
if ! python3 -c '
import sys, json
r = [r for r in json.loads(sys.argv[1]) if r.get("name") == "alpha"][0]
assert r.get("status") == "deployed" and int(r["revision"]) >= 2
v = json.loads(sys.argv[2]) or {}
assert int(v.get("replicaCount")) == 2 and v.get("message") == "production"
h = {int(x["revision"]): x for x in json.loads(sys.argv[3])}
# Not uninstalled and installed again: revision 1 keeps its time. Helm drops
# old revisions after --history-max (default 10), so skip this when it is gone.
assert sys.argv[4]
if h.get(1):
    assert h[1]["updated"] == sys.argv[4]
' "$LIST" "$A_V" "$A_H" "$A_REV1" 2>/dev/null; then
  echo "FAIL: release alpha must be upgraded in place with the values from /opt/course/7/values-prod.yaml (replicaCount 2, message production)"
  exit 1
fi

A_D=$(kubectl -n $NS get deployment alpha -o json 2>/dev/null)
[[ -n "$A_D" ]] || A_D='{}'
A_IP=$(kubectl -n $NS get service alpha -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
A_PAGE=$(curl -s --max-time 5 "http://${A_IP:-0.0.0.0}/" 2>/dev/null)
if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status", {})
assert d["spec"]["replicas"] == 2
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("readyReplicas") == 2 and s.get("updatedReplicas") == 2 and s.get("replicas") == 2
assert sys.argv[2].strip() == "production"
' "$A_D" "$A_PAGE" 2>/dev/null; then
  echo "FAIL: deployment alpha must run 2 ready, up-to-date pods, and service alpha must show the page production"
  exit 1
fi

B_H=$(helm history beta -n $NS --max 1000 -o json 2>/dev/null)
[[ -n "$B_H" ]] || B_H='[]'
B_V=$(helm get values beta -n $NS -o json 2>/dev/null)
B_V1=$(helm get values beta -n $NS --revision 1 -o json 2>/dev/null)
B_REV1=$(cat $STATE/m2-7-beta-rev1 2>/dev/null)
if ! python3 -c '
import sys, json
h = {int(x["revision"]): x for x in json.loads(sys.argv[1])}
last = h[max(h)]
assert max(h) >= 3 and last["status"] == "deployed"
assert last.get("description") == "Rollback to 1"
assert sys.argv[4]
if h.get(1):
    assert h[1]["updated"] == sys.argv[4]
# Revision 1 was installed with no values. When revision 1 is gone (history
# max), "helm get values --revision 1" prints nothing: compare with {} then.
v = json.loads(sys.argv[2] or "null") or {}
v1 = json.loads(sys.argv[3] or "null") or {}
assert v == v1
' "$B_H" "$B_V" "$B_V1" "$B_REV1" 2>/dev/null; then
  echo "FAIL: release beta must be rolled back to revision 1 (helm history shows Rollback to 1 as the deployed revision)"
  exit 1
fi

B_D=$(kubectl -n $NS get deployment beta -o json 2>/dev/null)
[[ -n "$B_D" ]] || B_D='{}'
B_IP=$(kubectl -n $NS get service beta -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
B_PAGE=$(curl -s --max-time 5 "http://${B_IP:-0.0.0.0}/" 2>/dev/null)
if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status", {})
assert d["spec"]["replicas"] == 1
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("readyReplicas") == 1 and s.get("updatedReplicas") == 1 and s.get("replicas") == 1
assert sys.argv[2].strip() == "welcome"
' "$B_D" "$B_PAGE" 2>/dev/null; then
  echo "FAIL: deployment beta must run 1 ready pod again, and service beta must show the page welcome"
  exit 1
fi

# Guard: gamma stays as it was (one revision, message=maintenance, not installed again).
G_H=$(helm history gamma -n $NS --max 1000 -o json 2>/dev/null)
[[ -n "$G_H" ]] || G_H='[]'
G_V=$(helm get values gamma -n $NS -o json 2>/dev/null)
[[ -n "$G_V" ]] || G_V='{}'
G_REV1=$(cat $STATE/m2-7-gamma-rev1 2>/dev/null)
if ! python3 -c '
import sys, json
h = json.loads(sys.argv[1])
assert len(h) == 1 and int(h[0]["revision"]) == 1 and h[0]["status"] == "deployed"
assert sys.argv[3] and h[0]["updated"] == sys.argv[3]
assert (json.loads(sys.argv[2]) or {}) == {"message": "maintenance"}
' "$G_H" "$G_V" "$G_REV1" 2>/dev/null; then
  echo "FAIL: release gamma must not be changed (one revision with message=maintenance)"
  exit 1
fi

echo "PASS: gamma found, alpha upgraded with values-prod.yaml, beta rolled back to revision 1"
