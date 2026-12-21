#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=storage
LOG=/opt/course/4/data/log.txt

PV=$(kubectl get pv storage-pv -o json 2>/dev/null)
[[ -n "$PV" ]] || PV='{}'
PVC=$(kubectl -n $NS get pvc data-pvc -o json 2>/dev/null)
[[ -n "$PVC" ]] || PVC='{}'
D=$(kubectl -n $NS get deployment writer -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'

# Shared Python: a storage quantity in bytes (1Gi, 1024Mi, 1073741824, 1G ...).
PY_Q='
import sys, json, re
def q(v):
    m = re.fullmatch(r"([0-9.]+)([KMGT]i?|[kmgt]|)", str(v).strip())
    f = {"": 1, "k": 10**3, "K": 10**3, "M": 10**6, "G": 10**9, "T": 10**12,
         "Ki": 2**10, "Mi": 2**20, "Gi": 2**30, "Ti": 2**40}[m.group(2)]
    return float(m.group(1)) * f
'

if ! python3 -c "$PY_Q"'
s = json.loads(sys.argv[1])["spec"]
assert q(s["capacity"]["storage"]) == 2**30
assert "ReadWriteOnce" in s.get("accessModes") or []
assert s.get("storageClassName") == "manual"
assert s["hostPath"]["path"].rstrip("/") == "/opt/course/4/data"
' "$PV" 2>/dev/null; then
  echo "FAIL: PersistentVolume storage-pv must have capacity 1Gi, access mode ReadWriteOnce, storageClassName manual and hostPath /opt/course/4/data"
  exit 1
fi

if ! python3 -c "$PY_Q"'
c = json.loads(sys.argv[1]); pv = json.loads(sys.argv[2])
s = c["spec"]
assert q(s["resources"]["requests"]["storage"]) == 500 * 2**20
assert "ReadWriteOnce" in s.get("accessModes") or []
assert s.get("storageClassName") == "manual"
assert c["status"]["phase"] == "Bound" and s.get("volumeName") == "storage-pv"
ref = pv["spec"].get("claimRef") or {}
assert pv["status"]["phase"] == "Bound" and ref.get("namespace") == "storage" and ref.get("name") == "data-pvc"
' "$PVC" "$PV" 2>/dev/null; then
  echo "FAIL: PersistentVolumeClaim data-pvc in namespace storage must request 500Mi (ReadWriteOnce, storageClassName manual) and be Bound to storage-pv"
  exit 1
fi

# Wait up to 30 s for a running rollout to finish (no wait without deployment writer).
NODE=""
for _ in $(seq 15); do
  P=$(kubectl -n $NS get pods -o json 2>/dev/null)
  [[ -n "$P" ]] || P='{"items":[]}'
  NODE=$(python3 -c '
import sys, json, re
d = json.loads(sys.argv[1]); s = d.get("status") or {}
spec = d["spec"]["template"]["spec"]
vols = {v["name"] for v in spec.get("volumes") or [] if (v.get("persistentVolumeClaim") or {}).get("claimName") == "data-pvc"}
cs = spec["containers"]
assert len(cs) == 1 and re.sub(r"^(docker\.io/)?(library/)?", "", cs[0]["image"]) == "busybox:1.37"
assert any(m["name"] in vols and m["mountPath"].rstrip("/") == "/data" for m in cs[0].get("volumeMounts") or [])
assert d["spec"]["replicas"] == 1
assert s.get("observedGeneration") == d["metadata"]["generation"]
assert s.get("replicas") == s.get("updatedReplicas") == s.get("readyReplicas") == s.get("availableReplicas") == 1
sel = d["spec"]["selector"].get("matchLabels") or {}
pods = [p for p in json.loads(sys.argv[2])["items"] if not p["metadata"].get("deletionTimestamp")
        and all((p["metadata"].get("labels") or {}).get(k) == v for k, v in sel.items())]
assert len(pods) == 1
assert any(c["type"] == "Ready" and c["status"] == "True" for c in pods[0]["status"].get("conditions") or [])
print(pods[0]["spec"]["nodeName"])
' "$D" "$P" 2>/dev/null)
  [[ -n "$NODE" || "$D" == '{}' ]] && break
  sleep 2
  D=$(kubectl -n $NS get deployment writer -o json 2>/dev/null)
  [[ -n "$D" ]] || D='{}'
done
if [[ -z "$NODE" ]]; then
  echo "FAIL: deployment writer must run 1 ready pod (busybox:1.37) that mounts claim data-pvc at /data"
  exit 1
fi

# The file on controlplane must grow: the pod appends a line every 5 seconds.
S1=$(stat -c %s "$LOG" 2>/dev/null || echo 0)
sleep 7
S2=$(stat -c %s "$LOG" 2>/dev/null || echo 0)
if [[ "$NODE" != controlplane || $S1 -eq 0 || $S2 -le $S1 ]]; then
  echo "FAIL: the writer pod must run on node controlplane, and /opt/course/4/data/log.txt there must get a new line every 5 seconds"
  exit 1
fi

echo "PASS: data-pvc is bound to storage-pv, and writer on controlplane appends to /opt/course/4/data/log.txt"
