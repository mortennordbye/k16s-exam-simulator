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

if [[ "$(kubectl get namespace dmz -o jsonpath='{.metadata.labels.zone}' 2>/dev/null)" != "dmz" ]]; then
  echo "FAIL: namespace dmz does not have label zone=dmz"
  exit 1
fi

if [[ "$(kubectl get namespace internal -o jsonpath='{.metadata.labels.zone}' 2>/dev/null)" != "internal" ]]; then
  echo "FAIL: namespace internal does not have label zone=internal"
  exit 1
fi

NP=$(kubectl get networkpolicy restrict-ingress-egress -n netpol-multi -o json 2>/dev/null)
if [[ -z "$NP" ]]; then
  echo "FAIL: NetworkPolicy restrict-ingress-egress not found in namespace netpol-multi"
  exit 1
fi

# Ingress: port 8080 from role=client in zone=dmz
FOUND_INGRESS=$(echo "$NP" | python3 -c "
import sys, json
d = json.load(sys.stdin)
for rule in d['spec'].get('ingress', []):
    ports = [p.get('port') for p in rule.get('ports', [])]
    if 8080 not in ports: continue
    for peer in rule.get('from', []):
        ns = peer.get('namespaceSelector', {}).get('matchLabels', {})
        ps = peer.get('podSelector', {}).get('matchLabels', {})
        if ns.get('zone') == 'dmz' and ps.get('role') == 'client':
            print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_INGRESS" != "ok" ]]; then
  echo "FAIL: no ingress rule for port 8080 from role=client in zone=dmz"
  exit 1
fi

# Egress: port 3306 to role=db in zone=internal
FOUND_DB=$(echo "$NP" | python3 -c "
import sys, json
d = json.load(sys.stdin)
for rule in d['spec'].get('egress', []):
    ports = [p.get('port') for p in rule.get('ports', [])]
    if 3306 not in ports: continue
    for peer in rule.get('to', []):
        ns = peer.get('namespaceSelector', {}).get('matchLabels', {})
        ps = peer.get('podSelector', {}).get('matchLabels', {})
        if ns.get('zone') == 'internal' and ps.get('role') == 'db':
            print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_DB" != "ok" ]]; then
  echo "FAIL: no egress rule for port 3306 to role=db in zone=internal"
  exit 1
fi

# Egress: UDP and TCP 53 to CoreDNS in kube-system
FOUND_DNS=$(echo "$NP" | python3 -c "
import sys, json
d = json.load(sys.stdin)
def dns_peer(p):
    ns = (p.get('namespaceSelector') or {}).get('matchLabels') or {}
    ps = (p.get('podSelector') or {}).get('matchLabels') or {}
    return ns.get('kubernetes.io/metadata.name') == 'kube-system' and ps.get('k8s-app') == 'kube-dns'
found = set()
for rule in d['spec'].get('egress', []):
    if not any(dns_peer(p) for p in rule.get('to', [])): continue
    for p in rule.get('ports', []):
        if p.get('port') == 53:
            found.add(p.get('protocol', 'TCP'))
print('ok' if {'UDP', 'TCP'} <= found else 'missing')
")
if [[ "$FOUND_DNS" != "ok" ]]; then
  echo "FAIL: no egress rule for UDP and TCP port 53 to pods k8s-app=kube-dns in namespace kube-system"
  exit 1
fi

if [[ "$(echo "$NP" | python3 -c "import sys,json; t=json.load(sys.stdin)['spec'].get('policyTypes',[]); print('ok' if 'Ingress' in t and 'Egress' in t else '')")" != "ok" ]]; then
  echo "FAIL: restrict-ingress-egress must have both Ingress and Egress in policyTypes"
  exit 1
fi

if ! grep -q 'name: *restrict-ingress-egress' /opt/cks3-netpol/restrict-ingress-egress.yaml 2>/dev/null; then
  echo "FAIL: /opt/cks3-netpol/restrict-ingress-egress.yaml not saved (it must hold the policy restrict-ingress-egress)"
  exit 1
fi

if ! npy "$NP" 'assert req(S.get("podSelector")) == L(app="app1")'; then
  echo "FAIL: restrict-ingress-egress must select exactly the pods with label app=app1"
  exit 1
fi

if ! npy "$NP" '
OK = {(("pods", labelled("zone", "dmz"), L(role="client")), ("TCP", 8080, None))}
assert combos("ingress") <= OK'; then
  echo "FAIL: restrict-ingress-egress allows more ingress than role=client pods in zone=dmz namespaces on TCP 8080"
  exit 1
fi

if ! npy "$NP" '
DNS = ("pods", frozenset(["kube-system"]), L(**{"k8s-app": "kube-dns"}))
OK = {(("pods", labelled("zone", "internal"), L(role="db")), ("TCP", 3306, None)),
      (DNS, ("UDP", 53, None)), (DNS, ("TCP", 53, None))}
assert combos("egress") <= OK'; then
  echo "FAIL: restrict-ingress-egress allows more egress than role=db in zone=internal on TCP 3306 and kube-dns in kube-system on UDP/TCP 53 (each peer only with its own ports)"
  exit 1
fi

if ! k16s_saved_matches /opt/cks3-netpol/restrict-ingress-egress.yaml NetworkPolicy restrict-ingress-egress netpol-multi; then
  echo "FAIL: /opt/cks3-netpol/restrict-ingress-egress.yaml does not match the live NetworkPolicy restrict-ingress-egress"
  exit 1
fi

echo "PASS: zone labels set; restrict-ingress-egress policy has correct ingress (8080/dmz), egress (3306/internal), and DNS (UDP/TCP 53 to kube-system) rules"