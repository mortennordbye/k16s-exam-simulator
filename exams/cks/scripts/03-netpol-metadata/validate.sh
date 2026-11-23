#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

NS="netpol-metadata"
POLICY="block-metadata"

if ! kubectl get networkpolicy "$POLICY" -n "$NS" &>/dev/null; then
  echo "FAIL: NetworkPolicy $POLICY not found in namespace $NS"
  exit 1
fi

RESULT=$(kubectl get networkpolicy "$POLICY" -n "$NS" -o json 2>/dev/null)

if ! python3 -c "
import sys,json
d=json.load(sys.stdin)
spec=d['spec']
rules=spec.get('egress',[])
assert rules, 'no egress rules found'

# Find ipBlock rule that has except 169.254.169.254/32
has_block=False
for r in rules:
  for peer in r.get('to',[]):
    ib=peer.get('ipBlock',{})
    if ib.get('cidr')=='0.0.0.0/0':
      exc=ib.get('except',[])
      if '169.254.169.254/32' in exc:
        has_block=True
      break

assert has_block, 'no egress ipBlock rule with cidr=0.0.0.0/0 except=[169.254.169.254/32]'

# policyTypes must include Egress
types=spec.get('policyTypes',[])
assert 'Egress' in types, f'policyTypes must include Egress, got {types}'

print('ok')
" <<< "$RESULT" 2>/dev/null | grep -q ok; then
  echo "FAIL: block-metadata must have egress ipBlock 0.0.0.0/0 with except 169.254.169.254/32"
  exit 1
fi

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

MD = ext('169.254.169.254')
TESTS = {
    'all_pods': all_pods,
    'metadata_blocked': lambda: not any(allows('Egress', MD, p, pr) for p, pr in ((80, 'TCP'), (443, 'TCP'), (53, 'UDP'))),
    'other_allowed': lambda: all(allows('Egress', t, p, pr) for t, p, pr in (
        (ext('8.8.8.8'), 443, 'TCP'), (ext('1.1.1.1'), 123, 'UDP'), (ext('169.254.169.253'), 80, 'TCP'),
        (pod('default', {'app': 'web'}, '10.244.3.3'), 8080, 'TCP'))),
    'dns_allowed': lambda: allows('Egress', pod('kube-system', {'k8s-app': 'kube-dns'}, '10.244.0.10'), 53, 'UDP'),
}
sys.exit(0 if TESTS[test]() else 1)
PYEOF
)
np_check() { python3 -c "$NP_PY" "$1" "$2" "$NS_JSON" >/dev/null 2>&1; }
# The policy must apply to all pods
if ! np_check all_pods "$RESULT"; then
  echo "FAIL: block-metadata must select all pods (podSelector: {})"
  exit 1
fi

# No rule may open the metadata endpoint
if ! np_check metadata_blocked "$RESULT"; then
  echo "FAIL: block-metadata still allows egress to 169.254.169.254 (another rule opens it)"
  exit 1
fi

# All other egress stays open (all IPs, all ports)
if ! np_check other_allowed "$RESULT"; then
  echo "FAIL: block-metadata must allow all other egress (all other IPs on all ports)"
  exit 1
fi

# DNS to kube-system pods on UDP 53
if ! np_check dns_allowed "$RESULT"; then
  echo "FAIL: block-metadata must allow DNS egress (UDP 53) to pods in kube-system"
  exit 1
fi

# Check saved YAML
if [[ ! -f /opt/cks-netpol/block-metadata.yaml ]]; then
  echo "FAIL: manifest not saved to /opt/cks-netpol/block-metadata.yaml"
  exit 1
fi

if ! k16s_saved_matches /opt/cks-netpol/block-metadata.yaml networkpolicy "$POLICY" "$NS"; then
  echo "FAIL: /opt/cks-netpol/block-metadata.yaml does not match the live NetworkPolicy $POLICY"
  exit 1
fi

echo "PASS: block-metadata NetworkPolicy correctly blocks 169.254.169.254/32 (cloud metadata endpoint)"
