#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

NS="netpol-ssh"
POLICY="allow-ssh-office"

if ! kubectl get networkpolicy "$POLICY" -n "$NS" &>/dev/null; then
  echo "FAIL: NetworkPolicy $POLICY not found in namespace $NS"
  exit 1
fi

RESULT=$(kubectl get networkpolicy "$POLICY" -n "$NS" -o json 2>/dev/null)

if ! python3 -c "
import sys,json
d=json.load(sys.stdin)
spec=d['spec']
ingress=spec.get('ingress',[])
assert ingress, 'no ingress rules'

# Find a rule with port 22 and the correct ipBlock
found_cidr=False
found_except=False
found_port=False
for r in ingress:
  for peer in r.get('from',[]):
    ib=peer.get('ipBlock',{})
    if ib.get('cidr')=='203.0.113.0/24':
      found_cidr=True
      exc=ib.get('except',[])
      if '203.0.113.128/25' in exc:
        found_except=True
  for p in r.get('ports',[]):
    if p.get('port')==22:
      found_port=True

assert found_cidr,  'ipBlock cidr 203.0.113.0/24 not found'
assert found_except,'except 203.0.113.128/25 not found'
assert found_port,  'port 22 not found in ingress rule'
print('ok')
" <<< "$RESULT" 2>/dev/null | grep -q ok; then
  echo "FAIL: allow-ssh-office must have ingress port 22 from 203.0.113.0/24 except 203.0.113.128/25"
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

OFFICE = ext('203.0.113.10')
TESTS = {
    'all_pods': all_pods,
    'office': lambda: allows('Ingress', OFFICE, 22) and allows('Ingress', ext('203.0.113.127'), 22),
    'except_denied': lambda: not any(allows('Ingress', ext(ip), 22) for ip in ('203.0.113.128', '203.0.113.200', '203.0.113.255')),
    'others': lambda: not any(allows('Ingress', t, 22) for t in
                              (ext('198.51.100.5'), ext('203.0.114.10'), pod('netpol-ssh', {}, '10.244.5.5'), pod('default', {'app': 'x'}, '10.244.6.6'))),
    'port_only': lambda: not (allows('Ingress', OFFICE, 80) or allows('Ingress', OFFICE, 22, 'UDP') or allows('Ingress', OFFICE, 2222)),
}
sys.exit(0 if TESTS[test]() else 1)
PYEOF
)
np_check() { python3 -c "$NP_PY" "$1" "$2" "$NS_JSON" >/dev/null 2>&1; }
# The policy must apply to all pods
if ! np_check all_pods "$RESULT"; then
  echo "FAIL: allow-ssh-office must select all pods (podSelector: {})"
  exit 1
fi

# TCP 22 from the office range (outside the except range) is allowed
if ! np_check office "$RESULT"; then
  echo "FAIL: allow-ssh-office must allow TCP 22 from 203.0.113.0/24 (outside 203.0.113.128/25)"
  exit 1
fi

# TCP 22 from the except range is denied
if ! np_check except_denied "$RESULT"; then
  echo "FAIL: allow-ssh-office still allows TCP 22 from the except range 203.0.113.128/25"
  exit 1
fi

# Other sources are denied
if ! np_check others "$RESULT"; then
  echo "FAIL: allow-ssh-office must deny ingress from sources outside 203.0.113.0/24 (other IPs, pods)"
  exit 1
fi

# Only TCP port 22 is open
if ! np_check port_only "$RESULT"; then
  echo "FAIL: allow-ssh-office must open only TCP port 22 (other ports or UDP 22 are open)"
  exit 1
fi

if [[ ! -f /opt/cks-netpol/allow-ssh-office.yaml ]]; then
  echo "FAIL: manifest not saved to /opt/cks-netpol/allow-ssh-office.yaml"
  exit 1
fi

if ! k16s_saved_matches /opt/cks-netpol/allow-ssh-office.yaml networkpolicy "$POLICY" "$NS"; then
  echo "FAIL: /opt/cks-netpol/allow-ssh-office.yaml does not match the live NetworkPolicy $POLICY"
  exit 1
fi

echo "PASS: allow-ssh-office permits TCP 22 from 203.0.113.0/24 (excluding 203.0.113.128/25)"
