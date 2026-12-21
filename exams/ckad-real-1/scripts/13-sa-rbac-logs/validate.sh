#!/usr/bin/env bash
set -o pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=observe
SA=system:serviceaccount:observe:monitor-sa
# k16s_can SUBJECT VERB RESOURCE NAMESPACE [NAME] (server preamble) reads the RBAC objects.
can() { k16s_can "$SA" "$@"; }

RB=$(kubectl -n $NS get rolebinding monitor-rb -o json 2>/dev/null)
[[ -n "$RB" ]] || RB='{}'
if ! python3 -c '
import sys, json
b = json.loads(sys.argv[1]); r = b.get("roleRef") or {}
assert r.get("kind") == "Role" and r.get("name") == "monitor-role"
assert any(s.get("kind") == "ServiceAccount" and s.get("name") == "monitor-sa" and s.get("namespace", "observe") in ("observe", "")
           for s in b.get("subjects") or [])
' "$RB" 2>/dev/null; then
  echo "FAIL: RoleBinding monitor-rb in namespace observe must bind Role monitor-role to ServiceAccount monitor-sa"
  exit 1
fi

if ! { can list pods $NS && can get configmaps $NS monitor-config; }; then
  echo "FAIL: ServiceAccount monitor-sa cannot list pods and get ConfigMap monitor-config in namespace observe"
  exit 1
fi

ROLE=$(kubectl -n $NS get role monitor-role -o json 2>/dev/null)
[[ -n "$ROLE" ]] || ROLE='{}'
if ! python3 -c '
import sys, json
got = set()
for rule in json.loads(sys.argv[1]).get("rules") or []:
    names = rule.get("resourceNames") or [""]
    for g in rule.get("apiGroups") or []:
        for r in rule.get("resources") or []:
            for v in rule.get("verbs") or []:
                for n in names:
                    got.add((g, r, v, n))
pods = {("", "pods", "list", "")}
assert got in (pods | {("", "configmaps", "get", "")}, pods | {("", "configmaps", "get", "monitor-config")})
' "$ROLE" 2>/dev/null || can get pods $NS || can watch pods $NS || can delete pods $NS || can create pods $NS ||
   can list configmaps $NS || can get secrets $NS || can list deployments.apps $NS || can list pods default; then
  echo "FAIL: Role monitor-role must allow only list on pods and get on configmaps, and monitor-sa must have no other access"
  exit 1
fi

D=$(kubectl -n $NS get deployment pod-monitor -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
P=$(kubectl -n $NS get pods -l app=pod-monitor -o json 2>/dev/null)
[[ -n "$P" ]] || P='{"items":[]}'
if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status") or {}
assert d["spec"]["template"]["spec"].get("serviceAccountName") == "monitor-sa"
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("replicas") == 1 and s.get("updatedReplicas") == 1 and s.get("readyReplicas") == 1
items = [p for p in json.loads(sys.argv[2])["items"] if not p["metadata"].get("deletionTimestamp")]
assert items and all(p["spec"].get("serviceAccountName") == "monitor-sa" for p in items)
' "$D" "$P" 2>/dev/null; then
  echo "FAIL: deployment pod-monitor must use ServiceAccount monitor-sa and its new pod must be rolled out and ready"
  exit 1
fi

# The newest running pod that uses monitor-sa. Its last loop (2 lines) must show only 200 answers.
POD=$(python3 -c '
import sys, json
items = [p for p in json.loads(sys.argv[1])["items"] if not p["metadata"].get("deletionTimestamp")
         and p["status"].get("phase") == "Running" and p["spec"].get("serviceAccountName") == "monitor-sa"]
items.sort(key=lambda p: p["metadata"]["creationTimestamp"])
print(items[-1]["metadata"]["name"] if items else "")' "$P" 2>/dev/null)
LOGOK=no
if [[ -n "$POD" ]]; then
  for _ in 1 2 3 4 5 6 7 8; do
    LOGS=$(kubectl -n $NS logs "$POD" -c monitor --tail=2 2>/dev/null)
    if grep -q 'list pods: 200 OK' <<< "$LOGS" && grep -q 'get configmap monitor-config: 200 OK' <<< "$LOGS" &&
       ! grep -qiE 'forbidden|: (403|401|000|error) ' <<< "$LOGS"; then
      LOGOK=yes
      break
    fi
    sleep 2
  done
fi
if [[ "$LOGOK" != "yes" ]]; then
  echo "FAIL: the newest pod-monitor pod still logs errors: its last lines must show 200 OK for list pods and get configmap monitor-config"
  exit 1
fi

WANT=$(cat /var/lib/k16s-ckad/13-container.sha256 2>/dev/null)
GOT=$(python3 -c '
import sys, json, hashlib
c = json.loads(sys.argv[1])["spec"]["template"]["spec"]["containers"][0]
print(hashlib.sha256(json.dumps([c.get("image"), c.get("command"), c.get("args")]).encode()).hexdigest())' "$D" 2>/dev/null)
if [[ -z "$WANT" || "$GOT" != "$WANT" ]]; then
  echo "FAIL: the container of deployment pod-monitor (image, command, args) must not change"
  exit 1
fi

echo "PASS: pod-monitor runs as monitor-sa with only list pods and get configmaps, and its API calls succeed"
