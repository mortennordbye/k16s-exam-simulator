#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

# NetworkPolicy evaluator. Prints "yes" or "no"; prints nothing on bad input,
# so a check that compares the output with "yes" or "no" fails when the policy is missing.
#   np "$NP" selects '<pod labels json>'
#   np "$NP" allows ingress|egress '<peer json>' PORT [PROTO]
# Peer: {"ns": NAME, "nsl": {ns labels}, "pl": {pod labels}} or {"ip": "A.B.C.D"}.
NPLIB=$(cat <<'PY'
import sys, json, ipaddress
def sel(s, labels):
    if s is None:
        return True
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
def peer_ok(pr, polns, p):
    if 'ipBlock' in pr:
        b = pr['ipBlock']
        net = ipaddress.ip_network(b.get('cidr', ''), strict=False)
        if 'ip' not in p:
            return net.prefixlen == 0
        ip = ipaddress.ip_address(p['ip'])
        if ip.version != net.version or ip not in net:
            return False
        for x in b.get('except') or []:
            xn = ipaddress.ip_network(x, strict=False)
            if ip.version == xn.version and ip in xn:
                return False
        return True
    if 'ip' in p:
        return False
    nsl = dict(p.get('nsl') or {})
    nsl['kubernetes.io/metadata.name'] = p['ns']
    if 'namespaceSelector' in pr and pr['namespaceSelector'] is not None:
        if not sel(pr['namespaceSelector'], nsl):
            return False
    elif p['ns'] != polns:
        return False
    return sel(pr.get('podSelector'), p.get('pl') or {})
def port_ok(ports, port, proto):
    if not ports:
        return True
    for q in ports:
        if (q.get('protocol') or 'TCP') != proto:
            continue
        v = q.get('port')
        if v is None:
            return True
        if isinstance(v, str):
            if not v.isdigit():
                continue
            v = int(v)
        end = q.get('endPort') or v
        if v <= port <= end:
            return True
    return False
a = sys.argv[1:]
d = json.loads(a[0])
spec = d['spec']
polns = d['metadata']['namespace']
if a[1] == 'selects':
    print('yes' if sel(spec.get('podSelector') or {}, json.loads(a[2])) else 'no')
    sys.exit(0)
direction, peer, port = a[2], json.loads(a[3]), int(a[4])
proto = a[5] if len(a) > 5 else 'TCP'
types = spec.get('policyTypes') or (['Ingress'] + (['Egress'] if 'egress' in spec else []))
if direction.capitalize() not in types:
    print('yes')
    sys.exit(0)
key = 'from' if direction == 'ingress' else 'to'
for r in spec.get(direction) or []:
    peers = r.get(key) or []
    if (not peers or any(peer_ok(x, polns, peer) for x in peers)) and port_ok(r.get('ports'), port, proto):
        print('yes')
        sys.exit(0)
print('no')
PY
)
np() { python3 -c "$NPLIB" "$@" 2>/dev/null; }

EDGE='{"ns":"edge","nsl":{"team":"edge"},"pl":{"app":"k16s-any"}}'
EDGE2='{"ns":"k16s-edge2","nsl":{"team":"edge"},"pl":{}}'

NSL=$(kubectl get namespace edge -o jsonpath='{.metadata.labels.team}' 2>/dev/null || true)
if [[ "$NSL" != "edge" ]]; then
  echo "FAIL: namespace edge is not labelled team=edge"
  exit 1
fi

NP=$(kubectl get networkpolicy proxy-lockdown -n netpol-proxy -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy proxy-lockdown not found in netpol-proxy"
  exit 1
}

if [[ "$(np "$NP" selects '{"app":"proxy"}')" != "yes" ]]; then
  echo "FAIL: podSelector does not target app=proxy"
  exit 1
fi

if [[ "$(np "$NP" selects '{}')" != "no" || "$(np "$NP" selects '{"app":"k16s-other"}')" != "no" ]]; then
  echo "FAIL: podSelector also selects pods without label app=proxy"
  exit 1
fi

TYPES=$(echo "$NP" | python3 -c "import sys,json; d=json.load(sys.stdin); print(','.join(sorted(d['spec'].get('policyTypes',[]))))" 2>/dev/null)
if [[ "$TYPES" != "Egress,Ingress" ]]; then
  echo "FAIL: policyTypes should be [Ingress, Egress], got: $TYPES"
  exit 1
fi

if [[ "$(np "$NP" allows ingress "$EDGE" 3128 TCP)" != "yes" || "$(np "$NP" allows ingress "$EDGE2" 3128 TCP)" != "yes" ]]; then
  echo "FAIL: no ingress rule allows TCP 3128 from namespaceSelector team=edge"
  exit 1
fi

if [[ "$(np "$NP" allows egress '{"ip":"10.20.0.10"}' 443 TCP)" != "yes" || "$(np "$NP" allows egress '{"ip":"10.20.255.250"}' 443 TCP)" != "yes" ]]; then
  echo "FAIL: no egress rule allows TCP 443 to CIDR 10.20.0.0/16"
  exit 1
fi

if [[ "$(np "$NP" allows ingress "$EDGE" 80 TCP)" != "no" || "$(np "$NP" allows ingress "$EDGE" 3128 UDP)" != "no" ]]; then
  echo "FAIL: ingress from team=edge namespaces is allowed on a port other than TCP 3128"
  exit 1
fi

if [[ "$(np "$NP" allows ingress '{"ns":"k16s-other","pl":{}}' 3128 TCP)" != "no" || "$(np "$NP" allows ingress '{"ns":"netpol-proxy","pl":{"app":"k16s-other"}}' 3128 TCP)" != "no" ]]; then
  echo "FAIL: ingress is allowed from namespaces that are not labelled team=edge"
  exit 1
fi

if [[ "$(np "$NP" allows egress '{"ip":"10.20.0.10"}' 80 TCP)" != "no" || "$(np "$NP" allows egress '{"ip":"10.20.0.10"}' 443 UDP)" != "no" ]]; then
  echo "FAIL: egress to 10.20.0.0/16 is allowed on a port other than TCP 443"
  exit 1
fi

if [[ "$(np "$NP" allows egress '{"ip":"10.21.0.10"}' 443 TCP)" != "no" || "$(np "$NP" allows egress '{"ip":"8.8.8.8"}' 443 TCP)" != "no" || "$(np "$NP" allows egress '{"ns":"k16s-other","pl":{}}' 443 TCP)" != "no" ]]; then
  echo "FAIL: egress is allowed to destinations outside 10.20.0.0/16"
  exit 1
fi

echo "PASS: proxy-lockdown correctly restricts ingress to team=edge:3128 and egress to 10.20.0.0/16:443"
