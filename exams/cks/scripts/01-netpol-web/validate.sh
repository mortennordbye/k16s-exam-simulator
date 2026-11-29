#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

POLICY="web-ingress-allow"
NS="netpol-web"

# Check policy exists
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

FE = pod('netpol-web', {'app': 'frontend'})
MON = [n for n, l in NSL.items() if l.get('team') == 'monitoring'] or ['monitoring']
MONPODS = [pod(n, l) for n in MON for l in ({}, {'app': 'prometheus'})]
OTHERS = ([pod('netpol-web', {}), pod('netpol-web', {'app': 'other'})]
          + [pod(n, {'app': 'other'}) for n in NSL if n not in MON and n != 'netpol-web']
          + [ext('192.0.2.10')])
PS = SPEC.get('podSelector')
TESTS = {
    'target': lambda: sel(PS, {'app': 'backend'}) and not sel(PS, {}) and not sel(PS, {'app': 'frontend'}),
    'allow': lambda: allows('Ingress', FE, 8080) and all(allows('Ingress', m, 9100) for m in MONPODS),
    'frontend_port': lambda: not allows('Ingress', FE, 9100) and not allows('Ingress', FE, 80),
    'monitoring_port': lambda: not any(allows('Ingress', m, p) for m in MONPODS for p in (8080, 80)),
    'others': lambda: not any(allows('Ingress', o, p) for o in OTHERS for p in (8080, 9100)),
}
sys.exit(0 if TESTS[test]() else 1)
PYEOF
)
np_check() { python3 -c "$NP_PY" "$1" "$2" "$NS_JSON" >/dev/null 2>&1; }
# Check podSelector targets app=backend pods (and not other pods)
if ! np_check target "$RESULT"; then
  echo "FAIL: policy podSelector must select the app=backend pods only"
  exit 1
fi

# Check ingress rules: frontend on 8080 AND any pod of team=monitoring namespaces on 9100
if ! np_check allow "$RESULT"; then
  echo "FAIL: ingress rules must include app=frontend on port 8080 AND team=monitoring ns on port 9100"
  exit 1
fi

# Port 8080 is for the frontend only: frontend must not reach other ports
if ! np_check frontend_port "$RESULT"; then
  echo "FAIL: app=frontend pods may reach app=backend only on port 8080 (not 9100 or other ports)"
  exit 1
fi

# Port 9100 is for the monitoring namespace only
if ! np_check monitoring_port "$RESULT"; then
  echo "FAIL: team=monitoring namespace pods may reach app=backend only on port 9100 (not 8080 or other ports)"
  exit 1
fi

# All other ingress is denied
if ! np_check others "$RESULT"; then
  echo "FAIL: other sources (other pods in $NS, other namespaces, external IPs) must be denied"
  exit 1
fi

# Check saved YAML file
if [[ ! -f /opt/cks-netpol/web-ingress-allow.yaml ]]; then
  echo "FAIL: manifest not saved to /opt/cks-netpol/web-ingress-allow.yaml"
  exit 1
fi

if ! k16s_saved_matches /opt/cks-netpol/web-ingress-allow.yaml networkpolicy "$POLICY" "$NS"; then
  echo "FAIL: /opt/cks-netpol/web-ingress-allow.yaml does not match the live NetworkPolicy $POLICY"
  exit 1
fi

echo "PASS: NetworkPolicy web-ingress-allow correctly restricts ingress to app=backend (frontend:8080, monitoring:9100)"
