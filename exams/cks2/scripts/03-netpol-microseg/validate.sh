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

API='{"ns":"netpol-internal","pl":{"role":"api"}}'
MET='{"ns":"netpol-internal","pl":{"role":"metrics"}}'

# Check deny-all-ingress
DENY_NP=$(kubectl get networkpolicy deny-all-ingress -n netpol-internal -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy deny-all-ingress not found in netpol-internal"
  exit 1
}
HAS_INGRESS_TYPE=$(echo "$DENY_NP" | python3 -c "
import sys,json; d=json.load(sys.stdin)
print('yes' if 'Ingress' in d['spec'].get('policyTypes',[]) else 'no')
" 2>/dev/null)
if [[ "$HAS_INGRESS_TYPE" != "yes" ]]; then
  echo "FAIL: deny-all-ingress missing policyTypes Ingress"
  exit 1
fi
# ingress key should be absent or empty
INGRESS_RULES=$(echo "$DENY_NP" | python3 -c "
import sys,json; d=json.load(sys.stdin)
print(len(d['spec'].get('ingress') or []))
" 2>/dev/null)
if [[ "$INGRESS_RULES" != "0" ]]; then
  echo "FAIL: deny-all-ingress should have no ingress rules (found ${INGRESS_RULES:-none})"
  exit 1
fi

if [[ "$(np "$DENY_NP" selects '{}')" != "yes" || "$(np "$DENY_NP" selects '{"role":"worker"}')" != "yes" ]]; then
  echo "FAIL: deny-all-ingress does not apply to all pods (podSelector must be empty)"
  exit 1
fi

if [[ "$(np "$DENY_NP" allows egress "$API" 7000 TCP)" != "yes" ]]; then
  echo "FAIL: deny-all-ingress also blocks egress (policyTypes must be Ingress only)"
  exit 1
fi

# Check worker-egress-internal
WORKER_NP=$(kubectl get networkpolicy worker-egress-internal -n netpol-internal -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy worker-egress-internal not found in netpol-internal"
  exit 1
}
if [[ "$(np "$WORKER_NP" selects '{"role":"worker"}')" != "yes" ]]; then
  echo "FAIL: worker-egress-internal podSelector does not target role=worker"
  exit 1
fi

if [[ "$(np "$WORKER_NP" selects '{}')" != "no" || "$(np "$WORKER_NP" selects '{"role":"api"}')" != "no" ]]; then
  echo "FAIL: worker-egress-internal also selects pods without label role=worker"
  exit 1
fi

if [[ "$(np "$WORKER_NP" allows egress "$API" 7000 TCP)" != "yes" ]]; then
  echo "FAIL: no egress rule for role=api on port 7000"
  exit 1
fi

if [[ "$(np "$WORKER_NP" allows egress "$MET" 9100 TCP)" != "yes" ]]; then
  echo "FAIL: no egress rule for role=metrics on port 9100"
  exit 1
fi

HAS_EGRESS_TYPE=$(echo "$WORKER_NP" | python3 -c "
import sys,json; d=json.load(sys.stdin)
print('yes' if 'Egress' in d['spec'].get('policyTypes',[]) else 'no')
" 2>/dev/null)
if [[ "$HAS_EGRESS_TYPE" != "yes" ]]; then
  echo "FAIL: worker-egress-internal missing policyTypes Egress"
  exit 1
fi

if [[ "$(np "$WORKER_NP" allows egress "$API" 9100 TCP)" != "no" || "$(np "$WORKER_NP" allows egress "$API" 7000 UDP)" != "no" ]]; then
  echo "FAIL: worker-egress-internal allows role=api on a port other than TCP 7000"
  exit 1
fi

if [[ "$(np "$WORKER_NP" allows egress "$MET" 7000 TCP)" != "no" || "$(np "$WORKER_NP" allows egress "$MET" 9100 UDP)" != "no" ]]; then
  echo "FAIL: worker-egress-internal allows role=metrics on a port other than TCP 9100"
  exit 1
fi

if [[ "$(np "$WORKER_NP" allows egress '{"ns":"netpol-internal","pl":{"role":"k16s-other"}}' 7000 TCP)" != "no" || \
      "$(np "$WORKER_NP" allows egress '{"ns":"k16s-other","pl":{"role":"api"}}' 7000 TCP)" != "no" || \
      "$(np "$WORKER_NP" allows egress '{"ip":"1.1.1.1"}' 443 TCP)" != "no" ]]; then
  echo "FAIL: worker-egress-internal allows egress to other destinations (other pods, other namespaces or IPs)"
  exit 1
fi

echo "PASS: deny-all-ingress blocks all ingress; worker-egress-internal allows api:7000 and metrics:9100 from role=worker"
