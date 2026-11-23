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

FE='{"ns":"netpol-expressions","pl":{"tier":"frontend"}}'
API='{"ns":"netpol-expressions","pl":{"tier":"api"}}'

NP=$(kubectl get networkpolicy backend-allow-tier -n netpol-expressions -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy backend-allow-tier not found in netpol-expressions"
  exit 1
}

if [[ "$(np "$NP" selects '{"app":"backend"}')" != "yes" ]]; then
  echo "FAIL: podSelector does not target app=backend"
  exit 1
fi

if [[ "$(np "$NP" selects '{}')" != "no" || "$(np "$NP" selects '{"tier":"frontend"}')" != "no" ]]; then
  echo "FAIL: podSelector also selects pods without label app=backend"
  exit 1
fi

FOUND=$(echo "$NP" | python3 -c "
import sys,json
d=json.load(sys.stdin)
for rule in d['spec'].get('ingress') or []:
    ports=[p.get('port') for p in rule.get('ports') or []]
    if 8080 not in ports:
        continue
    for peer in rule.get('from') or []:
        exprs=(peer.get('podSelector') or {}).get('matchExpressions') or []
        for e in exprs:
            if e.get('key')=='tier' and e.get('operator')=='In':
                vals=sorted(e.get('values') or [])
                if 'api' in vals and 'frontend' in vals:
                    print('ok'); sys.exit(0)
print('missing')
" 2>/dev/null)
if [[ "$FOUND" != "ok" ]]; then
  echo "FAIL: no ingress rule on port 8080 with matchExpressions tier In [frontend, api]"
  exit 1
fi

if [[ "$(np "$NP" allows ingress "$FE" 8080 TCP)" != "yes" || "$(np "$NP" allows ingress "$API" 8080 TCP)" != "yes" ]]; then
  echo "FAIL: ingress on TCP 8080 from tier=frontend and tier=api pods is not allowed"
  exit 1
fi

if [[ "$(np "$NP" allows ingress "$FE" 80 TCP)" != "no" || "$(np "$NP" allows ingress "$API" 8080 UDP)" != "no" ]]; then
  echo "FAIL: ingress is allowed on a port other than TCP 8080"
  exit 1
fi

if [[ "$(np "$NP" allows ingress '{"ns":"netpol-expressions","pl":{"tier":"k16s-other"}}' 8080 TCP)" != "no" || "$(np "$NP" allows ingress '{"ns":"netpol-expressions","pl":{}}' 8080 TCP)" != "no" ]]; then
  echo "FAIL: ingress is allowed from pods whose tier is not frontend or api"
  exit 1
fi

if [[ "$(np "$NP" allows ingress '{"ns":"k16s-other","pl":{"tier":"frontend"}}' 8080 TCP)" != "no" ]]; then
  echo "FAIL: ingress is allowed from tier=frontend pods in other namespaces (must be same namespace only)"
  exit 1
fi

echo "PASS: backend-allow-tier allows ingress:8080 from tier In [frontend,api] via matchExpressions"
