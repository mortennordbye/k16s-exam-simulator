#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

NS="netpol-intra"
POLICY="intra-namespace-only"

if ! kubectl get networkpolicy "$POLICY" -n "$NS" &>/dev/null; then
  echo "FAIL: NetworkPolicy $POLICY not found in namespace $NS"
  exit 1
fi

RESULT=$(kubectl get networkpolicy "$POLICY" -n "$NS" -o json 2>/dev/null)

# Behaviour model of one NetworkPolicy. Usage: np_check TEST POLICY_JSON
# Each TEST asks "does this policy allow traffic X?" for sample sources or
# destinations, so every valid way to write the policy passes.
NS_JSON=$(kubectl get namespaces -o json 2>/dev/null)
NP_PY=$(cat <<'PYEOF'
import sys, json, ipaddress
test = sys.argv[1]
np = json.loads(sys.argv[2])
NSL = {n['metadata']['name']: n['metadata'].get('labels') or {} for n in json.loads(sys.argv[3])['items']}
POL_NS = np['metadata']['namespace']
SPEC = np.get('spec') or {}
PT = SPEC.get('policyTypes') or (['Ingress'] + (['Egress'] if SPEC.get('egress') else []))

def sel(s, labels):
    s = s or {}
    for k, v in (s.get('matchLabels') or {}).items():
        if labels.get(k) != v:
            return False
    for e in s.get('matchExpressions') or []:
        k, op, vals = e.get('key'), e.get('operator'), e.get('values') or []
        if op == 'In' and (k not in labels or labels[k] not in vals): return False
        if op == 'NotIn' and k in labels and labels[k] in vals: return False
        if op == 'Exists' and k not in labels: return False
        if op == 'DoesNotExist' and k in labels: return False
    return True

def pod(ns, labels, ip='10.244.7.7'):
    return {'ns': ns, 'labels': labels, 'ip': ip}

def ext(ip):
    return {'ns': None, 'labels': None, 'ip': ip}

def peer_ok(p, t):
    ib = p.get('ipBlock')
    if ib:
        ip = ipaddress.ip_address(t['ip'])
        net = ipaddress.ip_network(ib['cidr'], strict=False)
        if ip.version != net.version or ip not in net: return False
        for x in ib.get('except') or []:
            xn = ipaddress.ip_network(x, strict=False)
            if ip.version == xn.version and ip in xn: return False
        return True
    if t['ns'] is None: return False
    if p.get('namespaceSelector') is not None:
        if not sel(p['namespaceSelector'], NSL.get(t['ns'], {'kubernetes.io/metadata.name': t['ns']})): return False
    elif t['ns'] != POL_NS: return False
    if p.get('podSelector') is not None and not sel(p['podSelector'], t['labels']): return False
    return True

def port_ok(ports, port, proto):
    if not ports: return True
    for p in ports:
        if (p.get('protocol') or 'TCP') != proto: continue
        pp = p.get('port')
        if pp is None: return True
        if isinstance(pp, int) and pp <= port <= (p.get('endPort') or pp): return True
    return False

def allows(direction, t, port, proto='TCP'):
    if direction not in PT: return True
    rk, pk = ('ingress', 'from') if direction == 'Ingress' else ('egress', 'to')
    for r in SPEC.get(rk) or []:
        peers = r.get(pk)
        if peers and not any(peer_ok(p, t) for p in peers): continue
        if port_ok(r.get('ports'), port, proto): return True
    return False

def all_pods():
    ps = SPEC.get('podSelector') or {}
    return not ps.get('matchLabels') and not ps.get('matchExpressions')

TESTS = {
    'all_pods': all_pods,
    'same_ns': lambda: all(allows('Ingress', pod('netpol-intra', l), p) for l in ({}, {'app': 'web'}, {'app': 'other'}) for p in (80, 8080)),
    'others': lambda: not any(allows('Ingress', t, 80) for t in
                              [pod(n, l) for n in NSL if n != 'netpol-intra' for l in ({}, {'app': 'web'})] + [ext('192.0.2.10')]),
}
sys.exit(0 if TESTS[test]() else 1)
PYEOF
)
np_check() { python3 -c "$NP_PY" "$1" "$2" "$NS_JSON" >/dev/null 2>&1; }
# The policy must apply to all pods
if ! np_check all_pods "$RESULT"; then
  echo "FAIL: intra-namespace-only must select all pods (podSelector: {})"
  exit 1
fi

# Ingress from every pod of the same namespace is allowed
# (namespaceSelector on kubernetes.io/metadata.name or podSelector: {} both work)
if ! np_check same_ns "$RESULT"; then
  echo "FAIL: intra-namespace-only must allow ingress from all pods in namespace netpol-intra"
  exit 1
fi

# Ingress from other namespaces and external IPs is denied
if ! np_check others "$RESULT"; then
  echo "FAIL: intra-namespace-only must deny ingress from other namespaces and external IPs"
  exit 1
fi

echo "PASS: intra-namespace-only restricts ingress to pods within the netpol-intra namespace"
