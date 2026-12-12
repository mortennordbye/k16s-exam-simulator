#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=apparmor-lab
PROFILE=k16s-web-guard

if ! aa-status --json 2>/dev/null | python3 -c "import sys,json; assert '$PROFILE' in json.load(sys.stdin).get('profiles',{})" 2>/dev/null; then
  echo "FAIL: the AppArmor profile from /opt/course/apparmor/web-guard is not loaded on controlplane"
  exit 1
fi

D=$(kubectl -n $NS get deployment guard -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
if ! python3 -c '
import sys, json, re
d = json.loads(sys.argv[1]); s = d.get("status", {}); t = d["spec"]["template"]["spec"]
c = [c for c in t["containers"] if c["name"] == "guard"][0]
img = re.sub(r"^(docker\.io/)?(library/)?", "", c["image"])
assert img == "busybox:1.37"
cmd = " ".join((c.get("command") or []) + (c.get("args") or []))
assert re.search(r"(^|[\s/])sleep 3600$", " ".join(cmd.split()))
assert d["spec"]["replicas"] == 1 and s.get("readyReplicas") == 1 and s.get("updatedReplicas") == 1
' "$D" 2>/dev/null; then
  echo "FAIL: deployment guard in namespace apparmor-lab must run 1 ready replica with container guard, image busybox:1.37 and command sleep 3600"
  exit 1
fi

if ! python3 -c '
import sys, json
t = json.loads(sys.argv[1])["spec"]["template"]["spec"]
c = [c for c in t["containers"] if c["name"] == "guard"][0]
p = (c.get("securityContext") or {}).get("appArmorProfile") or (t.get("securityContext") or {}).get("appArmorProfile") or {}
assert p.get("type") == "Localhost" and p.get("localhostProfile") == "k16s-web-guard"
' "$D" 2>/dev/null; then
  echo "FAIL: the pod template of guard does not use the AppArmor profile k16s-web-guard (field appArmorProfile, type Localhost)"
  exit 1
fi

POD=$(kubectl -n $NS get pods -l app=guard -o json 2>/dev/null | python3 -c '
import sys, json
for p in json.load(sys.stdin)["items"]:
    if p["status"].get("phase") == "Running" and not p["metadata"].get("deletionTimestamp"):
        print(p["metadata"]["name"], p["spec"].get("nodeName", "")); break' 2>/dev/null)
NODE=${POD#* }; POD=${POD%% *}
if [[ -z "$POD" || "$NODE" != "controlplane" ]]; then
  echo "FAIL: no running guard pod on node controlplane"
  exit 1
fi

OUT=$(timeout 20 kubectl -n $NS exec "$POD" -c guard -- sh -c 'echo k16s > /etc/k16s-aa-check' 2>&1)
if ! grep -qi "permission denied" <<< "$OUT"; then
  echo "FAIL: a write to /etc in container guard is not denied (profile not enforced)"
  exit 1
fi

echo "PASS: profile k16s-web-guard is loaded and enforced in deployment guard on controlplane"
