#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=configured

D=$(kubectl -n $NS get deployment reporter -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
# Python: container reporter and the volumes of the pod template.
PY_D='
import sys, json
spec = json.loads(sys.argv[1])["spec"]["template"]["spec"]
c = [c for c in spec["containers"] if c["name"] == "reporter"][0]
vols = {v["name"]: v for v in spec.get("volumes") or []}
mounts = c.get("volumeMounts") or []
'

if ! python3 -c "$PY_D"'
ok = False
for m in mounts:
    v = vols.get(m["name"]) or {}
    cm = v.get("configMap")
    if not cm or cm.get("name") != "reporter-config":
        continue
    items = cm.get("items")
    all_keys = not items or {(i["key"], i["path"]) for i in items} >= {("app.properties", "app.properties"), ("log.level", "log.level")}
    if all_keys and m["mountPath"].rstrip("/") == "/etc/reporter" and not m.get("subPath"):
        ok = True
assert ok
' "$D" 2>/dev/null; then
  echo "FAIL: container reporter must mount ConfigMap reporter-config as a volume at /etc/reporter with all keys"
  exit 1
fi

# The Secret volume: only key tls.key, at the file path /etc/tls/server.key, read-only, defaultMode 0400.
# Two forms give the same file: items (key tls.key, path server.key) mounted at /etc/tls, or a subPath
# mount at /etc/tls/server.key.
if ! python3 -c "$PY_D"'
ok = False
for m in mounts:
    v = vols.get(m["name"]) or {}
    s = v.get("secret")
    if not s or s.get("secretName") != "reporter-tls" or s.get("defaultMode") != 0o400:
        continue
    items = s.get("items")
    files = {i["path"]: i["key"] for i in items} if items else {"tls.crt": "tls.crt", "tls.key": "tls.key"}
    mp, sp = m["mountPath"].rstrip("/"), m.get("subPath")
    if sp:
        right = mp == "/etc/tls/server.key" and files.get(sp) == "tls.key"
    else:
        right = mp == "/etc/tls" and files == {"server.key": "tls.key"}
    if right and m.get("readOnly") is True:
        ok = True
assert ok
' "$D" 2>/dev/null; then
  echo "FAIL: container reporter must mount only key tls.key of Secret reporter-tls at /etc/tls/server.key, read-only, from a secret volume with defaultMode 0400"
  exit 1
fi

PODS=$(kubectl -n $NS get pods -l app=reporter -o json 2>/dev/null)
[[ -n "$PODS" ]] || PODS='{"items": []}'
# The one pod that is not being deleted.
POD=$(python3 -c '
import sys, json
p = [p for p in json.loads(sys.argv[1])["items"] if not p["metadata"].get("deletionTimestamp")]
print(p[0]["metadata"]["name"] if len(p) == 1 else "")
' "$PODS" 2>/dev/null)
CM=$(kubectl -n $NS get configmap reporter-config -o json 2>/dev/null)
[[ -n "$CM" ]] || CM='{}'
PROPS=$(timeout 15 kubectl -n $NS exec "${POD:-none}" -c reporter -- cat /etc/reporter/app.properties 2>/dev/null)
LEVEL=$(timeout 15 kubectl -n $NS exec "${POD:-none}" -c reporter -- cat /etc/reporter/log.level 2>/dev/null)
if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status", {})
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("readyReplicas") == 1 and s.get("updatedReplicas") == 1 and s.get("replicas") == 1
data = json.loads(sys.argv[2])["data"]
assert sys.argv[3].strip() == data["app.properties"].strip()
assert sys.argv[4].strip() == data["log.level"].strip()
' "$D" "$CM" "$PROPS" "$LEVEL" 2>/dev/null; then
  echo "FAIL: deployment reporter must be rolled out, and its pod must read /etc/reporter/app.properties and /etc/reporter/log.level from the ConfigMap"
  exit 1
fi

SEC=$(kubectl -n $NS get secret reporter-tls -o json 2>/dev/null)
[[ -n "$SEC" ]] || SEC='{}'
KEY=$(timeout 15 kubectl -n $NS exec "${POD:-none}" -c reporter -- cat /etc/tls/server.key 2>/dev/null)
LS=$(timeout 15 kubectl -n $NS exec "${POD:-none}" -c reporter -- ls /etc/tls 2>/dev/null)
MODE=$(timeout 15 kubectl -n $NS exec "${POD:-none}" -c reporter -- stat -L -c %a /etc/tls/server.key 2>/dev/null)
if ! python3 -c '
import sys, json, base64
key = base64.b64decode(json.loads(sys.argv[1])["data"]["tls.key"]).decode()
assert sys.argv[2].strip() and sys.argv[2].strip() == key.strip()
assert sys.argv[3].split() == ["server.key"]
assert sys.argv[4].strip() == "400"
' "$SEC" "$KEY" "$LS" "$MODE" 2>/dev/null; then
  echo "FAIL: the pod must have /etc/tls/server.key with the content of key tls.key and file mode 400, and no other file in /etc/tls"
  exit 1
fi

# Guard: image and command stay the same.
if ! python3 -c "$PY_D"'
assert c["image"] == "busybox:1.37" and c.get("command") == ["sh", "-c", "echo reporter started; sleep infinity"]
' "$D" 2>/dev/null; then
  echo "FAIL: container reporter must keep the image busybox:1.37 and its command"
  exit 1
fi

echo "PASS: reporter mounts the ConfigMap at /etc/reporter and the Secret key at /etc/tls/server.key with mode 0400"
