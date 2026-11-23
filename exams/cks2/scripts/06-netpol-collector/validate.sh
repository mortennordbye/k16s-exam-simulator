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

SHIP='{"ns":"netpol-logs","pl":{"role":"shipper"}}'
LOG='{"ns":"logging","nsl":{"purpose":"logging"},"pl":{"app":"k16s-any"}}'
LOG2='{"ns":"k16s-logging2","nsl":{"purpose":"logging"},"pl":{}}'

NSL=$(kubectl get namespace logging -o jsonpath='{.metadata.labels.purpose}' 2>/dev/null || true)
if [[ "$NSL" != "logging" ]]; then
  echo "FAIL: namespace logging is not labelled purpose=logging"
  exit 1
fi

NP=$(kubectl get networkpolicy collector-lockdown -n netpol-logs -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy collector-lockdown not found in netpol-logs"
  exit 1
}

if [[ "$(np "$NP" selects '{"app":"collector"}')" != "yes" ]]; then
  echo "FAIL: podSelector does not target app=collector"
  exit 1
fi

if [[ "$(np "$NP" selects '{}')" != "no" || "$(np "$NP" selects '{"role":"shipper"}')" != "no" ]]; then
  echo "FAIL: podSelector also selects pods without label app=collector"
  exit 1
fi

TYPES=$(echo "$NP" | python3 -c "import sys,json; d=json.load(sys.stdin); print(','.join(sorted(d['spec'].get('policyTypes',[]))))" 2>/dev/null)
if [[ "$TYPES" != "Egress,Ingress" ]]; then
  echo "FAIL: policyTypes should be [Ingress, Egress], got: $TYPES"
  exit 1
fi

if [[ "$(np "$NP" allows ingress "$SHIP" 5000 TCP)" != "yes" ]]; then
  echo "FAIL: no ingress rule allows TCP 5000 from role=shipper"
  exit 1
fi

# The two egress ports can be in one rule or in two rules: both give the same result.
if [[ "$(np "$NP" allows egress "$LOG" 5044 TCP)" != "yes" || "$(np "$NP" allows egress "$LOG2" 5044 TCP)" != "yes" ]]; then
  echo "FAIL: no egress rule allows TCP 5044 to namespaceSelector purpose=logging"
  exit 1
fi

if [[ "$(np "$NP" allows egress "$LOG" 9200 TCP)" != "yes" || "$(np "$NP" allows egress "$LOG2" 9200 TCP)" != "yes" ]]; then
  echo "FAIL: no egress rule allows TCP 9200 to namespaceSelector purpose=logging"
  exit 1
fi

if [[ "$(np "$NP" allows ingress "$SHIP" 80 TCP)" != "no" || "$(np "$NP" allows ingress "$SHIP" 5000 UDP)" != "no" ]]; then
  echo "FAIL: ingress from role=shipper is allowed on a port other than TCP 5000"
  exit 1
fi

if [[ "$(np "$NP" allows ingress '{"ns":"netpol-logs","pl":{"role":"k16s-other"}}' 5000 TCP)" != "no" || "$(np "$NP" allows ingress '{"ns":"k16s-other","pl":{"role":"shipper"}}' 5000 TCP)" != "no" ]]; then
  echo "FAIL: ingress is allowed from pods other than role=shipper in netpol-logs"
  exit 1
fi

if [[ "$(np "$NP" allows egress "$LOG" 80 TCP)" != "no" || "$(np "$NP" allows egress "$LOG" 5044 UDP)" != "no" ]]; then
  echo "FAIL: egress to purpose=logging namespaces is allowed on a port other than TCP 5044 and 9200"
  exit 1
fi

if [[ "$(np "$NP" allows egress '{"ns":"k16s-other","pl":{}}' 5044 TCP)" != "no" || "$(np "$NP" allows egress '{"ns":"netpol-logs","pl":{}}' 9200 TCP)" != "no" || "$(np "$NP" allows egress '{"ip":"8.8.8.8"}' 9200 TCP)" != "no" ]]; then
  echo "FAIL: egress is allowed to destinations outside namespaces labelled purpose=logging"
  exit 1
fi

echo "PASS: collector-lockdown allows shipper:5000 ingress and logging-ns:5044+9200 egress"
