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

DENY=$(kubectl get networkpolicy deny-all-egress -n netpol-external -o json 2>/dev/null) || true
[[ -n "$DENY" ]] || DENY='{}'
if [[ "$(echo "$DENY" | python3 -c "
import sys, json
s = json.load(sys.stdin).get('spec')
print('ok' if s and (s.get('podSelector') or {}) == {} and 'Egress' in s.get('policyTypes', []) and not s.get('egress') else '')
" 2>/dev/null)" != "ok" ]]; then
  echo "FAIL: deny-all-egress in netpol-external must select all pods (podSelector: {}), have Egress in policyTypes and no egress rules"
  exit 1
fi

NP=$(kubectl get networkpolicy allow-external-https -n netpol-external -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy allow-external-https not found in namespace netpol-external"
  exit 1
}

if [[ "$(echo "$NP" | python3 -c "import sys,json; print(((json.load(sys.stdin)['spec'].get('podSelector') or {}).get('matchLabels') or {}).get('app',''))" 2>/dev/null)" != "client" ]]; then
  echo "FAIL: allow-external-https must apply to pods with label app=client"
  exit 1
fi

FOUND_HTTPS=$(echo "$NP" | python3 -c "
import sys, json
d = json.load(sys.stdin)
for rule in d['spec'].get('egress', []):
    ports = [p.get('port') for p in rule.get('ports', [])]
    if 443 not in ports: continue
    for peer in rule.get('to', []):
        ib = peer.get('ipBlock', {})
        if ib.get('cidr') == '0.0.0.0/0':
            excepts = ib.get('except', [])
            if '169.254.169.254/32' in excepts and '10.10.0.0/16' in excepts:
                print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_HTTPS" != "ok" ]]; then
  echo "FAIL: no egress rule for TCP 443 to 0.0.0.0/0 with except 169.254.169.254/32 and 10.10.0.0/16"
  exit 1
fi

FOUND_DNS=$(echo "$NP" | python3 -c "
import sys, json
d = json.load(sys.stdin)
found = set()
for rule in d['spec'].get('egress', []):
    if not any(((p.get('namespaceSelector') or {}).get('matchLabels') or {}).get('kubernetes.io/metadata.name') == 'kube-system' for p in rule.get('to', [])):
        continue
    for p in rule.get('ports', []):
        if p.get('port') == 53:
            found.add(p.get('protocol', 'TCP'))
print('ok' if {'UDP', 'TCP'} <= found else 'missing')
")
if [[ "$FOUND_DNS" != "ok" ]]; then
  echo "FAIL: no egress rule for UDP and TCP port 53 to namespace kube-system (DNS)"
  exit 1
fi

if [[ ! -f /opt/cks3-netpol/allow-external-https.yaml ]]; then
  echo "FAIL: /opt/cks3-netpol/allow-external-https.yaml not saved"
  exit 1
fi

if ! npy "$DENY" 'assert S.get("policyTypes") == ["Egress"]'; then
  echo "FAIL: deny-all-egress must have policyTypes [Egress] only (an Ingress type also blocks all ingress of every pod)"
  exit 1
fi

if ! npy "$NP" 'assert req(S.get("podSelector")) == L(app="client")'; then
  echo "FAIL: allow-external-https must select exactly the pods with label app=client"
  exit 1
fi

if ! npy "$NP" 'assert "Egress" in (S.get("policyTypes") or [])'; then
  echo "FAIL: allow-external-https must have Egress in policyTypes"
  exit 1
fi

if ! npy "$NP" '
def ok(a, b):
    if a[0] == "ip":
        return a[1] == "0.0.0.0/0" and {"169.254.169.254/32", "10.10.0.0/16"} <= a[2] and b == ("TCP", 443, None)
    if a[0] == "pods":
        return a[1] == frozenset(["kube-system"]) and b in (("UDP", 53, None), ("TCP", 53, None))
    return False
assert all(ok(a, b) for a, b in combos("egress"))'; then
  echo "FAIL: allow-external-https allows more egress than TCP 443 to 0.0.0.0/0 (except 169.254.169.254/32 and 10.10.0.0/16) and UDP/TCP 53 to kube-system (each peer only with its own ports)"
  exit 1
fi

if ! k16s_saved_matches /opt/cks3-netpol/allow-external-https.yaml NetworkPolicy allow-external-https netpol-external; then
  echo "FAIL: /opt/cks3-netpol/allow-external-https.yaml does not match the live NetworkPolicy allow-external-https"
  exit 1
fi

echo "PASS: deny-all-egress in place; allow-external-https permits TCP 443 (0.0.0.0/0 except metadata) and DNS UDP/TCP 53 to kube-system"
