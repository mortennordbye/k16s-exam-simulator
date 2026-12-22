#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=rolling

D=$(kubectl -n $NS get deployment api -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'

if ! python3 -c '
import sys, json
st = json.loads(sys.argv[1])["spec"]["strategy"]
ru = st.get("rollingUpdate") or {}
assert st.get("type") == "RollingUpdate"
assert ru.get("maxSurge") == "50%" and ru.get("maxUnavailable") == "25%"
' "$D" 2>/dev/null; then
  echo "FAIL: deployment api must use RollingUpdate with maxSurge \"50%\" and maxUnavailable \"25%\" (percent values)"
  exit 1
fi

if ! python3 -c '
import sys, json, re
cs = json.loads(sys.argv[1])["spec"]["template"]["spec"]["containers"]
assert len(cs) == 1 and cs[0]["name"] == "web"
assert re.sub(r"^(docker\.io/)?(library/)?", "", cs[0]["image"]) == "nginx:1.27-alpine"
' "$D" 2>/dev/null; then
  echo "FAIL: deployment api must have one container, named web, with image nginx:1.27-alpine"
  exit 1
fi

# Wait while a rollout runs: a new revision (2 or higher) with 4 ready pods, all from its ReplicaSet.
# Stop at 35 s of script time so validate.sh stays well under its 60 s limit.
OK=""
for _ in $(seq 20); do
  [[ $SECONDS -lt 35 ]] || break
  RS=$(kubectl -n $NS get rs -l app=api -o json 2>/dev/null)
  [[ -n "$RS" ]] || RS='{"items":[]}'
  P=$(kubectl -n $NS get pods -l app=api -o json 2>/dev/null)
  [[ -n "$P" ]] || P='{"items":[]}'
  R=$(python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status") or {}
pods = [p for p in json.loads(sys.argv[3])["items"] if not p["metadata"].get("deletionTimestamp")]
moving = s.get("observedGeneration") != d["metadata"]["generation"] or len(pods) != 4 or not (
    s.get("replicas") == s.get("updatedReplicas") == s.get("readyReplicas") == s.get("availableReplicas") == 4)
try:
    assert d["spec"]["replicas"] == 4 and not moving
    uid = d["metadata"]["uid"]
    rev = d["metadata"]["annotations"]["deployment.kubernetes.io/revision"]
    assert int(rev) >= 2
    new = [r for r in json.loads(sys.argv[2])["items"]
           if any(o.get("uid") == uid for o in r["metadata"].get("ownerReferences") or [])
           and (r["metadata"].get("annotations") or {}).get("deployment.kubernetes.io/revision") == rev]
    assert len(new) == 1
    h = new[0]["metadata"]["labels"]["pod-template-hash"]
    for p in pods:
        assert p["metadata"]["labels"].get("pod-template-hash") == h
        assert any(c["type"] == "Ready" and c["status"] == "True" for c in p["status"].get("conditions") or [])
    print("ok")
except Exception:
    print("wait" if moving else "no")
' "$D" "$RS" "$P" 2>/dev/null)
  [[ "$R" == ok ]] && OK=yes
  [[ "$R" == wait ]] || break
  sleep 2
  D=$(kubectl -n $NS get deployment api -o json 2>/dev/null)
  [[ -n "$D" ]] || D='{}'
done
if [[ -z "$OK" ]]; then
  echo "FAIL: the rollout of a new revision of deployment api is not complete: 4 ready pods must all run the newest pod template"
  exit 1
fi

if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1])
assert d["metadata"]["uid"] == open(sys.argv[2]).read().strip()
assert int(d["metadata"]["annotations"]["deployment.kubernetes.io/revision"]) >= 2
' "$D" /var/lib/k16s-ckad/m2-6-uid 2>/dev/null; then
  echo "FAIL: deployment api was deleted and created again, or its rollout history has no new revision"
  exit 1
fi

echo "PASS: deployment api rolled out container web with nginx:1.27-alpine, maxSurge 50% and maxUnavailable 25%"
