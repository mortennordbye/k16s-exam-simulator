#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

# npy POLICY_JSON 'python asserts': runs the asserts with the helpers below.
# P = policy, S = spec, OWN = its namespace. A selector is compared by
# meaning (matchLabels and matchExpressions In are the same), a
# namespaceSelector by the set of live namespaces it selects.
NSJSON=$(kubectl get namespaces -o json 2>/dev/null)
[[ -n "$NSJSON" ]] || NSJSON='{"items":[]}'
NPLIB='
import sys, json
P = json.loads(sys.argv[1] or "{}"); S = P.get("spec") or {}
NSL = json.loads(sys.argv[2] or "{}").get("items") or []
OWN = (P.get("metadata") or {}).get("namespace", "")
def req(s):
    s = s or {}
    r = set((k, "In", (v,)) for k, v in (s.get("matchLabels") or {}).items())
    for e in s.get("matchExpressions") or []:
        r.add((e.get("key"), e.get("operator"), tuple(sorted(e.get("values") or []))))
    return frozenset(r)
def L(**kv): return frozenset((k, "In", (v,)) for k, v in kv.items())
def match(s, lb):
    for k, op, vs in req(s):
        if op == "In" and lb.get(k) not in vs: return False
        if op == "NotIn" and k in lb and lb[k] in vs: return False
        if op == "Exists" and k not in lb: return False
        if op == "DoesNotExist" and k in lb: return False
    return True
def nss(s): return frozenset(n["metadata"]["name"] for n in NSL if match(s, n["metadata"].get("labels") or {}))
def labelled(k, v): return frozenset(n["metadata"]["name"] for n in NSL if (n["metadata"].get("labels") or {}).get(k) == v)
def peer(p):
    if "ipBlock" in p:
        b = p["ipBlock"]; return ("ip", b.get("cidr"), frozenset(b.get("except") or []))
    ns = nss(p["namespaceSelector"]) if "namespaceSelector" in p else frozenset([OWN])
    return ("pods", ns, req(p.get("podSelector")))
def port(p): return (p.get("protocol") or "TCP", p.get("port"), p.get("endPort"))
def combos(kind):
    key = "from" if kind == "ingress" else "to"
    out = set()
    for r in S.get(kind) or []:
        peers = [peer(p) for p in r.get(key) or []] or [("any",)]
        ports = [port(p) for p in r.get("ports") or []] or [("any",)]
        out |= set((a, b) for a in peers for b in ports)
    return out
'
npy() { python3 -c "$NPLIB
$2" "$1" "$NSJSON" >/dev/null 2>&1; }

NS="netpol-ssh"
POLICY="allow-ssh-office"

if ! kubectl get networkpolicy "$POLICY" -n "$NS" &>/dev/null; then
  echo "FAIL: NetworkPolicy $POLICY not found in namespace $NS"
  exit 1
fi

RESULT=$(kubectl get networkpolicy "$POLICY" -n "$NS" -o json)

if ! python3 -c "
import sys,json
d=json.load(sys.stdin)
spec=d['spec']
ingress=spec.get('ingress',[])
assert (spec.get('podSelector') or {}) == {}, 'must apply to all pods'
ok=False
for r in ingress:
  peers=[p.get('ipBlock',{}) for p in r.get('from',[])]
  ports=[p.get('port') for p in r.get('ports',[])]
  if 22 in ports and any(b.get('cidr')=='203.0.113.0/24' and '203.0.113.128/25' in b.get('except',[]) for b in peers):
    ok=True
assert ok
print('ok')
" <<< "$RESULT" 2>/dev/null | grep -q ok; then
  echo "FAIL: allow-ssh-office must select all pods and have one ingress rule with port 22 from 203.0.113.0/24 except 203.0.113.128/25"
  exit 1
fi

if [[ ! -f /opt/cks-netpol/allow-ssh-office.yaml ]]; then
  echo "FAIL: manifest not saved to /opt/cks-netpol/allow-ssh-office.yaml"
  exit 1
fi

NP=$(kubectl get networkpolicy "$POLICY" -n "$NS" -o json 2>/dev/null)
if ! npy "$NP" '
OK = {(("ip", "203.0.113.0/24", frozenset(["203.0.113.128/25"])), ("TCP", 22, None))}
assert "Ingress" in (S.get("policyTypes") or []) and combos("ingress") <= OK'; then
  echo "FAIL: allow-ssh-office must allow ingress only on TCP 22 and only from 203.0.113.0/24 except 203.0.113.128/25 (no other ports, protocols or sources)"
  exit 1
fi

if ! k16s_saved_matches /opt/cks-netpol/allow-ssh-office.yaml NetworkPolicy allow-ssh-office netpol-ssh; then
  echo "FAIL: /opt/cks-netpol/allow-ssh-office.yaml does not match the live NetworkPolicy allow-ssh-office"
  exit 1
fi

echo "PASS: allow-ssh-office permits TCP 22 from 203.0.113.0/24 (excluding 203.0.113.128/25)"
