#!/usr/bin/env bash
set -o pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=capacity
FILE=/opt/course/14/node02-memory.txt

# The same field the candidate reads.
ALLOC=$(kubectl get node node02 -o jsonpath='{.status.allocatable.memory}' 2>/dev/null)
D=$(kubectl -n $NS get deployment batch-worker -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
# py 'asserts': Q(x) = a quantity as a number (cpu in cores, memory in bytes), A = allocatable memory of node02,
# R = resources of container worker, MI = 1 Mi in bytes.
py() { python3 -c '
import sys, json, re
from decimal import Decimal
SUF = {"m": Decimal("0.001"), "": Decimal(1), "k": Decimal(10)**3, "M": Decimal(10)**6, "G": Decimal(10)**9,
       "T": Decimal(10)**12, "Ki": Decimal(2)**10, "Mi": Decimal(2)**20, "Gi": Decimal(2)**30, "Ti": Decimal(2)**40}
def Q(x):
    m = re.fullmatch(r"([0-9]+(?:\.[0-9]+)?)(?:[eE]([0-9]+))?(m|k|M|G|T|Ki|Mi|Gi|Ti|)", str(x).strip())
    return Decimal(m.group(1)) * Decimal(10) ** int(m.group(2) or 0) * SUF[m.group(3)]
MI = Decimal(2)**20
A = Q(sys.argv[1])
d = json.loads(sys.argv[2])
def R():
    cs = d["spec"]["template"]["spec"]["containers"]
    return [c for c in cs if c["name"] == "worker"][0].get("resources") or {}
'"$1" "$ALLOC" "$D" "${@:2}" >/dev/null 2>&1; }

CONTENT=$(head -c 200 "$FILE" 2>/dev/null)
# Kubernetes shows the value in Ki. The same value in Mi (rounded) or in bytes is also accepted: within 1Mi.
if ! py '
v = Q(sys.argv[3].split()[0])
assert abs(v - A) < MI' "$CONTENT"; then
  echo "FAIL: $FILE must hold the allocatable memory of node node02 ($ALLOC)"
  exit 1
fi

# Rule: one tenth of the allocatable memory, rounded down to whole Mi. A value between that and the exact
# tenth (for example in Ki) is also accepted. The limit must be equal to the request.
if ! py '
r = R(); want_lo = (A / 10 / MI).to_integral_value(rounding="ROUND_FLOOR") * MI
req = Q(r["requests"]["memory"])
assert want_lo <= req <= A / 10
assert Q(r["limits"]["memory"]) == req'; then
  echo "FAIL: container worker must request one tenth of node02 allocatable memory (rounded down to Mi) with a memory limit equal to the request"
  exit 1
fi

if ! py '
assert Q(R()["requests"]["cpu"]) == Q("100m")'; then
  echo "FAIL: container worker must request cpu 100m"
  exit 1
fi

# Wait a little for a rollout that is still running (bounded: about 15 s).
OK=no
for _ in 1 2 3 4 5 6; do
  D=$(kubectl -n $NS get deployment batch-worker -o json 2>/dev/null)
  [[ -n "$D" ]] || D='{}'
  P=$(kubectl -n $NS get pods -l app=batch-worker -o json 2>/dev/null)
  [[ -n "$P" ]] || P='{"items":[]}'
  if py '
s = d.get("status") or {}; t = d["spec"]["template"]["spec"]
assert d["spec"]["replicas"] == 4
assert [c["image"] for c in t["containers"]] == ["nginx:1.27-alpine"]
assert t.get("nodeSelector") == {"kubernetes.io/hostname": "node02"}
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("readyReplicas") == 4 and s.get("updatedReplicas") == 4 and s.get("availableReplicas") == 4
items = [p for p in json.loads(sys.argv[3])["items"] if not p["metadata"].get("deletionTimestamp")]
assert len(items) == 4
for p in items:
    assert p["spec"].get("nodeName") == "node02"
    assert any(c["type"] == "Ready" and c["status"] == "True" for c in p["status"].get("conditions") or [])' "$P"; then
    OK=yes
    break
  fi
  # Not scaled at all: no need to wait.
  py 'assert d["spec"]["replicas"] == 4' || break
  sleep 2
done
if [[ "$OK" != "yes" ]]; then
  echo "FAIL: deployment batch-worker must run 4 ready, up-to-date pods on node02 (image and node selector unchanged)"
  exit 1
fi

LR=$(kubectl -n $NS get limitrange defaults -o json 2>/dev/null)
[[ -n "$LR" ]] || LR='{}'
if ! py '
lr = json.loads(sys.argv[3])
ok = False
for l in (lr.get("spec") or {}).get("limits") or []:
    if l.get("type") != "Container":
        continue
    dr = l.get("defaultRequest") or {}; df = l.get("default") or {}
    if (Q(dr.get("cpu", "0")) == Q("50m") and Q(dr.get("memory", "0")) == Q("64Mi")
            and Q(df.get("cpu", "0")) == Q("200m") and Q(df.get("memory", "0")) == Q("128Mi")):
        ok = True
assert ok' "$LR"; then
  echo "FAIL: LimitRange defaults in namespace capacity must set for containers default request 50m/64Mi and default limit 200m/128Mi"
  exit 1
fi

echo "PASS: batch-worker requests a tenth of node02 allocatable memory and runs 4 pods on node02; LimitRange defaults is set"
