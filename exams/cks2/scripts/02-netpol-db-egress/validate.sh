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

DB='{"ns":"data-store","nsl":{"tier":"database"},"pl":{"app":"db"}}'
DNS='{"ns":"kube-system","pl":{"k8s-app":"kube-dns"}}'

NSL=$(kubectl get namespace data-store -o jsonpath='{.metadata.labels.tier}' 2>/dev/null || true)
if [[ "$NSL" != "database" ]]; then
  echo "FAIL: namespace data-store is not labelled tier=database"
  exit 1
fi

# Check deny-egress-all
kubectl get networkpolicy deny-egress-all -n netpol-db-egress -o json >/dev/null 2>&1 || {
  echo "FAIL: NetworkPolicy deny-egress-all not found in netpol-db-egress"
  exit 1
}
DENY_NP=$(kubectl get networkpolicy deny-egress-all -n netpol-db-egress -o json 2>/dev/null)
HAS_EGRESS_TYPE=$(echo "$DENY_NP" | python3 -c "
import sys,json; d=json.load(sys.stdin)
print('yes' if 'Egress' in d['spec'].get('policyTypes',[]) else 'no')
" 2>/dev/null)
if [[ "$HAS_EGRESS_TYPE" != "yes" ]]; then
  echo "FAIL: deny-egress-all does not have policyTypes Egress"
  exit 1
fi

if [[ "$(np "$DENY_NP" selects '{}')" != "yes" || "$(np "$DENY_NP" selects '{"app":"backend"}')" != "yes" ]]; then
  echo "FAIL: deny-egress-all does not apply to all pods in netpol-db-egress"
  exit 1
fi

DENY_RULES=$(echo "$DENY_NP" | python3 -c "import sys,json; print(len(json.load(sys.stdin)['spec'].get('egress') or []))" 2>/dev/null)
if [[ "$DENY_RULES" != "0" ]]; then
  echo "FAIL: deny-egress-all must have no egress rules (found ${DENY_RULES:-none})"
  exit 1
fi

if [[ "$(np "$DENY_NP" allows ingress '{"ns":"k16s-other","pl":{}}' 80 TCP)" != "yes" ]]; then
  echo "FAIL: deny-egress-all also blocks ingress (policyTypes must be Egress only)"
  exit 1
fi

# Check backend-egress-db
kubectl get networkpolicy backend-egress-db -n netpol-db-egress -o json >/dev/null 2>&1 || {
  echo "FAIL: NetworkPolicy backend-egress-db not found in netpol-db-egress"
  exit 1
}
DB_NP=$(kubectl get networkpolicy backend-egress-db -n netpol-db-egress -o json 2>/dev/null)
if [[ "$(np "$DB_NP" allows egress "$DB" 5432 TCP)" != "yes" ]]; then
  echo "FAIL: backend-egress-db does not allow egress to app=db in tier=database namespace on port 5432"
  exit 1
fi

if [[ "$(np "$DB_NP" selects '{"app":"backend"}')" != "yes" ]]; then
  echo "FAIL: backend-egress-db podSelector does not select app=backend"
  exit 1
fi

if [[ "$(np "$DB_NP" selects '{}')" != "no" || "$(np "$DB_NP" selects '{"app":"k16s-other"}')" != "no" ]]; then
  echo "FAIL: backend-egress-db also selects pods without label app=backend"
  exit 1
fi

if [[ "$(np "$DB_NP" allows egress '{"ns":"data-store","nsl":{"tier":"database"},"pl":{"app":"k16s-other"}}' 5432 TCP)" != "no" || \
      "$(np "$DB_NP" allows egress '{"ns":"k16s-other","pl":{"app":"db"}}' 5432 TCP)" != "no" || \
      "$(np "$DB_NP" allows egress '{"ns":"netpol-db-egress","pl":{"app":"db"}}' 5432 TCP)" != "no" ]]; then
  echo "FAIL: backend-egress-db allows more than app=db pods in tier=database namespaces (namespaceSelector and podSelector must be in one peer)"
  exit 1
fi

if [[ "$(np "$DB_NP" allows egress "$DB" 80 TCP)" != "no" || "$(np "$DB_NP" allows egress "$DB" 5432 UDP)" != "no" ]]; then
  echo "FAIL: backend-egress-db allows a port other than TCP 5432 to the database pods"
  exit 1
fi

# Check allow-dns
kubectl get networkpolicy allow-dns -n netpol-db-egress -o json >/dev/null 2>&1 || {
  echo "FAIL: NetworkPolicy allow-dns not found in netpol-db-egress"
  exit 1
}
DNS_NP=$(kubectl get networkpolicy allow-dns -n netpol-db-egress -o json 2>/dev/null)
if [[ "$(np "$DNS_NP" allows egress "$DNS" 53 UDP)" != "yes" ]]; then
  echo "FAIL: allow-dns does not permit egress on port 53"
  exit 1
fi

if [[ "$(np "$DNS_NP" allows egress "$DNS" 53 TCP)" != "yes" ]]; then
  echo "FAIL: allow-dns does not permit egress to kube-system on TCP port 53"
  exit 1
fi

if [[ "$(np "$DNS_NP" selects '{}')" != "yes" || "$(np "$DNS_NP" selects '{"app":"backend"}')" != "yes" ]]; then
  echo "FAIL: allow-dns does not apply to all pods in netpol-db-egress"
  exit 1
fi

if [[ "$(np "$DNS_NP" allows egress '{"ns":"k16s-other","pl":{"k8s-app":"kube-dns"}}' 53 UDP)" != "no" || "$(np "$DNS_NP" allows egress '{"ip":"8.8.8.8"}' 53 UDP)" != "no" ]]; then
  echo "FAIL: allow-dns allows port 53 to namespaces other than kube-system"
  exit 1
fi

if [[ "$(np "$DNS_NP" allows egress "$DNS" 80 TCP)" != "no" ]]; then
  echo "FAIL: allow-dns allows ports other than 53 to kube-system"
  exit 1
fi

echo "PASS: deny-egress-all, backend-egress-db (5432 to tier=database), and allow-dns (port 53) all correct"
