#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=delivery

# The number before the rollback (saved by setup) is right. After the rollback the same template has a new
# number: that number is also accepted when the deployment now runs nginx:1.27-alpine.
WANT=$(cat /var/lib/k16s-ckad/5-revision 2>/dev/null)
NOW=$(kubectl -n $NS get deployment api -o go-template='{{index .metadata.annotations "deployment.kubernetes.io/revision"}} {{(index .spec.template.spec.containers 0).image}}' 2>/dev/null)
GOT=$(tr -d '[:space:]' < /opt/course/5/revision.txt 2>/dev/null)
if [[ -z "$WANT" || -z "$GOT" ]] || [[ "$GOT" != "$WANT" && "$GOT nginx:1.27-alpine" != "$NOW" ]]; then
  echo "FAIL: /opt/course/5/revision.txt must hold only the revision number that used nginx:1.27-alpine"
  exit 1
fi

D=$(kubectl -n $NS get deployment api -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
P=$(kubectl -n $NS get pods -l app=api -o json 2>/dev/null)
[[ -n "$P" ]] || P='{"items":[]}'
if ! python3 -c '
import sys, json, re
d = json.loads(sys.argv[1]); s = d.get("status") or {}
img = lambda c: re.sub(r"^(docker\.io/)?(library/)?", "", c["image"])
cs = d["spec"]["template"]["spec"]["containers"]
assert len(cs) == 1 and img(cs[0]) == "nginx:1.27-alpine"
assert d["spec"]["replicas"] == 3
assert s.get("observedGeneration") == d["metadata"]["generation"]
assert s.get("replicas") == s.get("updatedReplicas") == s.get("readyReplicas") == s.get("availableReplicas") == 3
pods = [p for p in json.loads(sys.argv[2])["items"] if not p["metadata"].get("deletionTimestamp")]
assert len(pods) == 3
assert all(img(c) == "nginx:1.27-alpine" for p in pods for c in p["spec"]["containers"])
' "$D" "$P" 2>/dev/null; then
  echo "FAIL: deployment api must run 3 ready replicas with image nginx:1.27-alpine and no broken pods"
  exit 1
fi

if ! python3 -c '
import sys, json
st = json.loads(sys.argv[1])["spec"]["strategy"]
ru = st.get("rollingUpdate") or {}
assert st.get("type") == "RollingUpdate"
assert type(ru.get("maxSurge")) is int and ru["maxSurge"] == 1
assert type(ru.get("maxUnavailable")) is int and ru["maxUnavailable"] == 0
' "$D" 2>/dev/null; then
  echo "FAIL: deployment api must use RollingUpdate with maxSurge 1 and maxUnavailable 0 (whole numbers, not percent)"
  exit 1
fi

echo "PASS: deployment api runs nginx:1.27-alpine again with maxSurge 1 and maxUnavailable 0"
