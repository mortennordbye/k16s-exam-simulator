#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

NS="netpol-egress"

# Check default-deny-egress exists and has empty egress rules
if ! kubectl get networkpolicy default-deny-egress -n "$NS" &>/dev/null; then
  echo "FAIL: NetworkPolicy default-deny-egress not found in $NS"
  exit 1
fi

DENY=$(kubectl get networkpolicy default-deny-egress -n "$NS" -o json 2>/dev/null)
if ! python3 -c "
import sys,json
d=json.load(sys.stdin)
spec=d['spec']
# policyTypes must include Egress
types=spec.get('policyTypes',[])
assert 'Egress' in types, f'policyTypes must include Egress, got {types}'
# egress must be absent or empty
egress=spec.get('egress',[])
assert len(egress)==0, f'egress rules must be empty for deny-all, got {egress}'
print('ok')
" <<< "$DENY" 2>/dev/null | grep -q ok; then
  echo "FAIL: default-deny-egress must have policyTypes=[Egress] and empty egress rules"
  exit 1
fi

ALLOW=$(kubectl get networkpolicy allow-dns-and-cache -n "$NS" -o json 2>/dev/null)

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

DNS = pod('kube-system', {'k8s-app': 'kube-dns'}, '10.244.0.10')
CACHE = pod('netpol-egress', {'app': 'cache'}, '10.244.1.20')
TESTS = {
    'all_pods': all_pods,
    'allow': lambda: allows('Egress', DNS, 53, 'UDP') and allows('Egress', CACHE, 6379),
    'dns_only': lambda: not any(allows('Egress', t, 53, 'UDP') for t in
                                [pod(n, {'k8s-app': 'kube-dns'}) for n in NSL if n != 'kube-system'] + [ext('8.8.8.8')]),
    'cache_only': lambda: not any(allows('Egress', t, 6379) for t in
                                  [pod('netpol-egress', {}), pod('netpol-egress', {'app': 'other'}), DNS]
                                  + [pod(n, {'app': 'other'}) for n in NSL if n != 'netpol-egress']),
    'no_other': lambda: not (allows('Egress', CACHE, 80) or allows('Egress', DNS, 443)
                             or allows('Egress', ext('8.8.8.8'), 443) or allows('Egress', pod('default', {'app': 'web'}), 80)),
}
sys.exit(0 if TESTS[test]() else 1)
PYEOF
)
np_check() { python3 -c "$NP_PY" "$1" "$2" "$NS_JSON" >/dev/null 2>&1; }
# default-deny-egress must apply to every pod in the namespace
if ! np_check all_pods "$DENY"; then
  echo "FAIL: default-deny-egress must select all pods (podSelector: {})"
  exit 1
fi

# Check allow-dns-and-cache exists
if ! kubectl get networkpolicy allow-dns-and-cache -n "$NS" &>/dev/null; then
  echo "FAIL: NetworkPolicy allow-dns-and-cache not found in $NS"
  exit 1
fi

# allow-dns-and-cache must apply to every pod in the namespace
if ! np_check all_pods "$ALLOW"; then
  echo "FAIL: allow-dns-and-cache must select all pods (podSelector: {})"
  exit 1
fi

# Required egress: UDP 53 to kube-system pods, TCP 6379 to app=cache pods
if ! np_check allow "$ALLOW"; then
  echo "FAIL: allow-dns-and-cache must have egress rules for DNS (UDP 53) and cache (TCP 6379)"
  exit 1
fi

# DNS egress only to kube-system, not to other namespaces or external IPs
if ! np_check dns_only "$ALLOW"; then
  echo "FAIL: allow-dns-and-cache allows UDP 53 to destinations outside namespace kube-system"
  exit 1
fi

# Port 6379 only to app=cache pods
if ! np_check cache_only "$ALLOW"; then
  echo "FAIL: allow-dns-and-cache allows TCP 6379 to pods without label app=cache"
  exit 1
fi

# No other egress (other ports to cache or kube-system, external traffic)
if ! np_check no_other "$ALLOW"; then
  echo "FAIL: allow-dns-and-cache allows more egress than UDP 53 to kube-system and TCP 6379 to app=cache"
  exit 1
fi

echo "PASS: default-deny-egress blocks all egress; allow-dns-and-cache permits DNS (UDP 53) and cache (TCP 6379)"
