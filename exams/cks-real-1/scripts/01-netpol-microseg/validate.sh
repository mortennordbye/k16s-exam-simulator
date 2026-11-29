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

# Check deny-all-ingress
DENY_NP=$(kubectl get networkpolicy deny-all-ingress -n netpol-internal -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy deny-all-ingress not found in netpol-internal"
  exit 1
}
HAS_INGRESS_TYPE=$(echo "$DENY_NP" | python3 -c "
import sys,json; d=json.load(sys.stdin)
print('yes' if 'Ingress' in d['spec'].get('policyTypes',[]) else 'no')
")
if [[ "$HAS_INGRESS_TYPE" != "yes" ]]; then
  echo "FAIL: deny-all-ingress missing policyTypes Ingress"
  exit 1
fi
# ingress key should be absent or empty
INGRESS_RULES=$(echo "$DENY_NP" | python3 -c "
import sys,json; d=json.load(sys.stdin)
print(len(d['spec'].get('ingress',[])))
")
if [[ "$INGRESS_RULES" != "0" ]]; then
  echo "FAIL: deny-all-ingress should have no ingress rules (found $INGRESS_RULES)"
  exit 1
fi
if [[ "$(echo "$DENY_NP" | python3 -c 'import sys,json; print(json.load(sys.stdin)["spec"].get("podSelector") or {})' 2>/dev/null)" != "{}" ]]; then
  echo "FAIL: deny-all-ingress must select all pods (podSelector: {})"
  exit 1
fi

if ! npy "$DENY_NP" 'assert S.get("policyTypes") == ["Ingress"]'; then
  echo "FAIL: deny-all-ingress must have policyTypes [Ingress] only (an Egress type also blocks all egress of every pod)"
  exit 1
fi

# Check worker-egress-internal
WORKER_NP=$(kubectl get networkpolicy worker-egress-internal -n netpol-internal -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy worker-egress-internal not found in netpol-internal"
  exit 1
}
WORKER_PS=$(echo "$WORKER_NP" | python3 -c "
import sys,json; d=json.load(sys.stdin)
print(d['spec']['podSelector'].get('matchLabels',{}).get('role',''))
")
if [[ "$WORKER_PS" != "worker" ]]; then
  echo "FAIL: worker-egress-internal podSelector does not target role=worker"
  exit 1
fi

FOUND_API=$(echo "$WORKER_NP" | python3 -c "
import sys,json
d=json.load(sys.stdin)
for rule in d['spec'].get('egress',[]):
    ports=[p.get('port') for p in rule.get('ports',[])]
    if 7000 in ports:
        for peer in rule.get('to',[]):
            if peer.get('podSelector',{}).get('matchLabels',{}).get('role')=='api':
                print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_API" != "ok" ]]; then
  echo "FAIL: no egress rule for role=api on port 7000"
  exit 1
fi

FOUND_METRICS=$(echo "$WORKER_NP" | python3 -c "
import sys,json
d=json.load(sys.stdin)
for rule in d['spec'].get('egress',[]):
    ports=[p.get('port') for p in rule.get('ports',[])]
    if 9100 in ports:
        for peer in rule.get('to',[]):
            if peer.get('podSelector',{}).get('matchLabels',{}).get('role')=='metrics':
                print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_METRICS" != "ok" ]]; then
  echo "FAIL: no egress rule for role=metrics on port 9100"
  exit 1
fi

HAS_EGRESS_TYPE=$(echo "$WORKER_NP" | python3 -c "
import sys,json; d=json.load(sys.stdin)
print('yes' if 'Egress' in d['spec'].get('policyTypes',[]) else 'no')
")
if [[ "$HAS_EGRESS_TYPE" != "yes" ]]; then
  echo "FAIL: worker-egress-internal missing policyTypes Egress"
  exit 1
fi

if ! npy "$WORKER_NP" 'assert req(S.get("podSelector")) == L(role="worker")'; then
  echo "FAIL: worker-egress-internal must select exactly the pods with label role=worker"
  exit 1
fi

if ! npy "$WORKER_NP" '
OK = {(("pods", frozenset([OWN]), L(role="api")), ("TCP", 7000, None)),
      (("pods", frozenset([OWN]), L(role="metrics")), ("TCP", 9100, None))}
assert combos("egress") <= OK'; then
  echo "FAIL: worker-egress-internal allows more egress than role=api on TCP 7000 and role=metrics on TCP 9100 (each peer only with its own port, no other peers or ports)"
  exit 1
fi

echo "PASS: deny-all-ingress blocks all ingress; worker-egress-internal allows api:7000 and metrics:9100 from role=worker"
