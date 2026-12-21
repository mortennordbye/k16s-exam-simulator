#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=inventory

S=$(kubectl -n $NS get secret db-credentials -o json 2>/dev/null)
if ! python3 -c '
import sys, json, base64
data = json.loads(sys.argv[1]).get("data") or {}
assert base64.b64decode(data["username"]).decode() == "inventory_app"
assert base64.b64decode(data["password"]).decode() == "Inv3ntory-2026"
' "$S" 2>/dev/null; then
  echo "FAIL: secret db-credentials must have key username=inventory_app and key password=Inv3ntory-2026 (no extra newline)"
  exit 1
fi

D=$(kubectl -n $NS get deployment db-client -o json 2>/dev/null)
# Python: env(name) gives the one env entry of container "client" with this name.
ENV_PY='
import sys, json
d = json.loads(sys.argv[1])
c = [c for c in d["spec"]["template"]["spec"]["containers"] if c["name"] == "client"][0]
def env(name):
    e = [e for e in c.get("env") or [] if e["name"] == name]
    assert len(e) == 1 and "value" not in e[0]
    return e[0]["valueFrom"]
'

if ! python3 -c "$ENV_PY"'
for var, key in (("DB_USER", "username"), ("DB_PASSWORD", "password")):
    ref = env(var)["secretKeyRef"]
    assert ref["name"] == "db-credentials" and ref["key"] == key
' "$D" 2>/dev/null; then
  echo "FAIL: env DB_USER and DB_PASSWORD of container client must come from secret db-credentials keys username and password (secretKeyRef, no plain value)"
  exit 1
fi

if ! python3 -c "$ENV_PY"'
ref = env("DB_HOST")["configMapKeyRef"]
assert ref["name"] == "db-config" and ref["key"] == "host"
' "$D" 2>/dev/null; then
  echo "FAIL: env DB_HOST of container client must come from configmap db-config key host (configMapKeyRef, no plain value)"
  exit 1
fi

PODS=$(kubectl -n $NS get pods -l app=db-client -o json 2>/dev/null)
# The one pod that is not being deleted.
POD=$(python3 -c '
import sys, json
p = [p for p in json.loads(sys.argv[1])["items"] if not p["metadata"].get("deletionTimestamp")]
print(p[0]["metadata"]["name"] if len(p) == 1 else "")
' "$PODS" 2>/dev/null)
PENV=$(kubectl -n $NS exec "${POD:-none}" -c client -- env 2>/dev/null)
if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status", {})
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("readyReplicas") == 1 and s.get("updatedReplicas") == 1 and s.get("replicas") == 1
# The pod runs the new template: no plain values left in its env.
pod = [p for p in json.loads(sys.argv[3])["items"] if p["metadata"]["name"] == sys.argv[4]][0]
c = [c for c in pod["spec"]["containers"] if c["name"] == "client"][0]
assert all("value" not in e for e in c.get("env") or [] if e["name"] in ("DB_USER", "DB_PASSWORD", "DB_HOST"))
env = dict(l.split("=", 1) for l in sys.argv[2].splitlines() if "=" in l)
assert env.get("DB_USER") == "inventory_app"
assert env.get("DB_PASSWORD") == "Inv3ntory-2026"
assert env.get("DB_HOST") == "postgres.inventory.svc.cluster.local"
' "$D" "$PENV" "$PODS" "$POD" 2>/dev/null; then
  echo "FAIL: the running db-client pod must be rolled out and see DB_USER, DB_PASSWORD and DB_HOST with the original values"
  exit 1
fi

# Guard: image and command stay the same.
if ! python3 -c "$ENV_PY"'
assert c["image"] == "busybox:1.37" and c.get("command") == ["sleep", "infinity"]
' "$D" 2>/dev/null; then
  echo "FAIL: container client must keep the image busybox:1.37 and the command sleep infinity"
  exit 1
fi

echo "PASS: db-client reads DB_USER and DB_PASSWORD from secret db-credentials and DB_HOST from configmap db-config"
