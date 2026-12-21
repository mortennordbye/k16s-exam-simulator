#!/usr/bin/env bash
set -o pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=quota-team

D=$(kubectl -n $NS get deployment worker -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
# py 'asserts': R = resources of container worker, Q(x) = a quantity as a number (cpu in cores, memory in bytes).
py() { python3 -c '
import sys, json, re
from decimal import Decimal
d = json.loads(sys.argv[1])
cs = d["spec"]["template"]["spec"]["containers"]
R = [c for c in cs if c["name"] == "worker"][0].get("resources") or {}
SUF = {"m": Decimal("0.001"), "": Decimal(1), "k": Decimal(10)**3, "M": Decimal(10)**6, "G": Decimal(10)**9,
       "Ki": Decimal(2)**10, "Mi": Decimal(2)**20, "Gi": Decimal(2)**30}
def Q(x):
    m = re.fullmatch(r"([0-9.]+)(m|k|M|G|Ki|Mi|Gi|)", str(x))
    return Decimal(m.group(1)) * SUF[m.group(2)]
'"$1" "$D" >/dev/null 2>&1; }

if ! py '
r = R["requests"]
assert Q(r["cpu"]) == Q("200m") and Q(r["memory"]) == Q("256Mi")'; then
  echo "FAIL: container worker must request cpu 200m and memory 256Mi"
  exit 1
fi

if ! py '
l = R["limits"]
assert Q(l["cpu"]) == Q("400m") and Q(l["memory"]) == Q("512Mi")'; then
  echo "FAIL: container worker must have limits of twice the requests: cpu 400m and memory 512Mi"
  exit 1
fi

if ! py '
s = d.get("status") or {}
assert d["spec"]["replicas"] == 4 and cs[0]["image"] == "nginx:1.27-alpine"
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("readyReplicas") == 4 and s.get("updatedReplicas") == 4 and s.get("availableReplicas") == 4'; then
  echo "FAIL: deployment worker must run 4 ready, up-to-date replicas with image nginx:1.27-alpine"
  exit 1
fi

WANT=$(cat /var/lib/k16s-ckad/14-quota.sha256 2>/dev/null)
GOT=$(kubectl -n $NS get resourcequota team-quota -o json 2>/dev/null | python3 -c '
import sys, json, hashlib
print(hashlib.sha256(json.dumps(json.load(sys.stdin)["spec"], sort_keys=True).encode()).hexdigest())' 2>/dev/null)
if [[ -z "$WANT" || "$GOT" != "$WANT" ]]; then
  echo "FAIL: ResourceQuota team-quota in namespace quota-team must not change"
  exit 1
fi

echo "PASS: worker requests 200m/256Mi with limits 400m/512Mi and runs 4 replicas inside team-quota"
