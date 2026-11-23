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

FE='{"ns":"netpol-cross","pl":{"role":"frontend"}}'
OPS='{"ns":"ops-tools","nsl":{"team":"ops"},"pl":{"app":"k16s-any"}}'
OPS2='{"ns":"k16s-ops2","nsl":{"team":"ops"},"pl":{}}'

NSL=$(kubectl get namespace ops-tools -o jsonpath='{.metadata.labels.team}' 2>/dev/null || true)
if [[ "$NSL" != "ops" ]]; then
  echo "FAIL: namespace ops-tools is not labelled team=ops"
  exit 1
fi

NP=$(kubectl get networkpolicy api-ingress -n netpol-cross -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy api-ingress not found in namespace netpol-cross"
  exit 1
}

# Check podSelector targets app=api
if [[ "$(np "$NP" selects '{"app":"api"}')" != "yes" ]]; then
  echo "FAIL: podSelector does not target app=api"
  exit 1
fi

if [[ "$(np "$NP" selects '{}')" != "no" || "$(np "$NP" selects '{"role":"frontend"}')" != "no" ]]; then
  echo "FAIL: podSelector also selects pods without label app=api"
  exit 1
fi

# Must have at least 2 ingress rules
RULE_COUNT=$(echo "$NP" | python3 -c "import sys,json; d=json.load(sys.stdin); print(len(d['spec'].get('ingress') or []))" 2>/dev/null)
if (( ${RULE_COUNT:-0} < 2 )); then
  echo "FAIL: expected at least 2 ingress rules, found ${RULE_COUNT:-0}"
  exit 1
fi

# Port 8081 from role=frontend in the same namespace
if [[ "$(np "$NP" allows ingress "$FE" 8081 TCP)" != "yes" ]]; then
  echo "FAIL: no ingress rule allows port 8081 from podSelector role=frontend"
  exit 1
fi

# Port 8443 from every pod in namespaces labelled team=ops
if [[ "$(np "$NP" allows ingress "$OPS" 8443 TCP)" != "yes" || "$(np "$NP" allows ingress "$OPS2" 8443 TCP)" != "yes" ]]; then
  echo "FAIL: no ingress rule allows port 8443 from namespaceSelector team=ops"
  exit 1
fi

if [[ "$(np "$NP" allows ingress "$FE" 8443 TCP)" != "no" || "$(np "$NP" allows ingress "$FE" 8081 UDP)" != "no" ]]; then
  echo "FAIL: role=frontend pods can reach a port other than TCP 8081"
  exit 1
fi

if [[ "$(np "$NP" allows ingress "$OPS" 8081 TCP)" != "no" || "$(np "$NP" allows ingress "$OPS" 8443 UDP)" != "no" ]]; then
  echo "FAIL: pods in team=ops namespaces can reach a port other than TCP 8443"
  exit 1
fi

if [[ "$(np "$NP" allows ingress '{"ns":"netpol-cross","pl":{"role":"k16s-other"}}' 8081 TCP)" != "no" || "$(np "$NP" allows ingress '{"ns":"netpol-cross","pl":{"role":"k16s-other"}}' 8443 TCP)" != "no" ]]; then
  echo "FAIL: other pods in netpol-cross (not role=frontend) are allowed in"
  exit 1
fi

if [[ "$(np "$NP" allows ingress '{"ns":"k16s-other","pl":{"role":"frontend"}}' 8081 TCP)" != "no" || "$(np "$NP" allows ingress '{"ns":"k16s-other","pl":{"role":"frontend"}}' 8443 TCP)" != "no" ]]; then
  echo "FAIL: pods from other namespaces (not team=ops) are allowed in"
  exit 1
fi

echo "PASS: api-ingress NetworkPolicy correctly allows frontend:8081 and ops-namespace:8443 to app=api pods"
