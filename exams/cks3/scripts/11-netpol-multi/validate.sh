#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

# NP_PY: python prelude for NetworkPolicy checks. Reads the policy JSON on
# stdin, argv[1] is the policy namespace. allowed(d, "ingress"|"egress")
# returns the set of (peer, (protocol, port)) pairs the rules allow, so peers
# and ports in any order and any valid style compare the same.
NP_PY='
import sys, json
NS = sys.argv[1] if len(sys.argv) > 1 else ""
def reqs(sel):
    if sel is None:
        return frozenset()
    out = set((k, v) for k, v in (sel.get("matchLabels") or {}).items())
    for e in sel.get("matchExpressions") or []:
        vals = e.get("values") or []
        if e.get("operator") == "In" and len(vals) == 1:
            out.add((e.get("key"), vals[0]))
        else:
            out.add(("?expr", json.dumps(e, sort_keys=True)))
    return frozenset(out)
def S(*kv):
    return frozenset(kv)
def peer(p):
    if "ipBlock" in p:
        ib = p["ipBlock"] or {}
        return ("ip", ib.get("cidr"), tuple(sorted(ib.get("except") or [])))
    pods = reqs(p.get("podSelector"))
    if "namespaceSelector" in p:
        ns = reqs(p.get("namespaceSelector"))
        if ns == S(("kubernetes.io/metadata.name", NS)):
            return ("same", pods)
        return ("ns", ns, pods)
    return ("same", pods)
def allowed(d, kind):
    key = "from" if kind == "ingress" else "to"
    out = set()
    for r in d.get("spec", {}).get(kind) or []:
        peers = [peer(p) for p in (r.get(key) or [])] or [("any",)]
        ports = []
        for p in r.get("ports") or []:
            port = p.get("port", "*")
            if p.get("endPort") is not None:
                port = "%s-%s" % (port, p.get("endPort"))
            ports.append((p.get("protocol") or "TCP", port))
        for a in peers:
            for b in ports or [("any", "*")]:
                out.add((a, b))
    return out
def selects(d):
    return reqs(d.get("spec", {}).get("podSelector"))
def types(d):
    return set(d.get("spec", {}).get("policyTypes") or [])
d = json.load(sys.stdin)
'

for ns_label in "dmz=zone=dmz" "internal=zone=internal"; do
  NS="${ns_label%%=*}"
  LABEL="${ns_label#*=}"
  KEY="${LABEL%%=*}"
  VAL="${LABEL#*=}"
  ACTUAL=$(kubectl get namespace "$NS" -o jsonpath="{.metadata.labels.$KEY}" 2>/dev/null)
  if [[ "$ACTUAL" != "$VAL" ]]; then
    echo "FAIL: namespace $NS does not have label $LABEL (got: '$ACTUAL')"
    exit 1
  fi
done

NP=$(kubectl get networkpolicy restrict-ingress-egress -n netpol-multi -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy restrict-ingress-egress not found in namespace netpol-multi"
  exit 1
}

# Ingress: port 8080 from role=client in zone=dmz
FOUND_INGRESS=$(echo "$NP" | python3 -c "
import sys, json
ml = lambda s: dict(list((s or {}).get('matchLabels', {}).items()) + [(e['key'], e['values'][0]) for e in (s or {}).get('matchExpressions', []) if e.get('operator') == 'In' and len(e.get('values', [])) == 1])
d = json.load(sys.stdin)
for rule in d['spec'].get('ingress', []):
    ports = [p.get('port') for p in rule.get('ports', [])]
    if 8080 not in ports: continue
    for peer in rule.get('from', []):
        ns = ml(peer.get('namespaceSelector'))
        ps = ml(peer.get('podSelector'))
        if ns.get('zone') == 'dmz' and ps.get('role') == 'client':
            print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_INGRESS" != "ok" ]]; then
  echo "FAIL: no ingress rule for port 8080 from role=client in zone=dmz"
  exit 1
fi

# Egress: port 3306 to role=db in zone=internal
FOUND_DB=$(echo "$NP" | python3 -c "
import sys, json
ml = lambda s: dict(list((s or {}).get('matchLabels', {}).items()) + [(e['key'], e['values'][0]) for e in (s or {}).get('matchExpressions', []) if e.get('operator') == 'In' and len(e.get('values', [])) == 1])
d = json.load(sys.stdin)
for rule in d['spec'].get('egress', []):
    ports = [p.get('port') for p in rule.get('ports', [])]
    if 3306 not in ports: continue
    for peer in rule.get('to', []):
        ns = ml(peer.get('namespaceSelector'))
        ps = ml(peer.get('podSelector'))
        if ns.get('zone') == 'internal' and ps.get('role') == 'db':
            print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_DB" != "ok" ]]; then
  echo "FAIL: no egress rule for port 3306 to role=db in zone=internal"
  exit 1
fi

# Egress: UDP 53 to same namespace
FOUND_DNS=$(echo "$NP" | python3 -c "
import sys, json
ml = lambda s: dict(list((s or {}).get('matchLabels', {}).items()) + [(e['key'], e['values'][0]) for e in (s or {}).get('matchExpressions', []) if e.get('operator') == 'In' and len(e.get('values', [])) == 1])
d = json.load(sys.stdin)
for rule in d['spec'].get('egress', []):
    for p in rule.get('ports', []):
        if p.get('port') == 53 and p.get('protocol','TCP') == 'UDP':
            print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_DNS" != "ok" ]]; then
  echo "FAIL: no egress rule for UDP port 53 (DNS)"
  exit 1
fi

if [[ ! -f /opt/cks3-netpol/restrict-ingress-egress.yaml ]]; then
  echo "FAIL: /opt/cks3-netpol/restrict-ingress-egress.yaml not saved"
  exit 1
fi

R=$(kubectl get networkpolicy restrict-ingress-egress -n netpol-multi -o json 2>/dev/null | python3 -c "$NP_PY
print('ok' if selects(d) == S(('app', 'app1')) else 'bad')
" netpol-multi 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: restrict-ingress-egress podSelector must select exactly app=app1"
  exit 1
fi

R=$(kubectl get networkpolicy restrict-ingress-egress -n netpol-multi -o json 2>/dev/null | python3 -c "$NP_PY
print('ok' if {'Ingress', 'Egress'} <= types(d) else 'bad')
" netpol-multi 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: restrict-ingress-egress policyTypes must include both Ingress and Egress"
  exit 1
fi

R=$(kubectl get networkpolicy restrict-ingress-egress -n netpol-multi -o json 2>/dev/null | python3 -c "$NP_PY
want = {(('ns', S(('zone', 'dmz')), S(('role', 'client'))), ('TCP', 8080))}
print('ok' if allowed(d, 'ingress') == want else 'bad')
" netpol-multi 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: restrict-ingress-egress ingress must allow only TCP 8080 from role=client pods in zone=dmz namespaces"
  exit 1
fi

R=$(kubectl get networkpolicy restrict-ingress-egress -n netpol-multi -o json 2>/dev/null | python3 -c "$NP_PY
want = {(('ns', S(('zone', 'internal')), S(('role', 'db'))), ('TCP', 3306)), (('same', S()), ('UDP', 53))}
print('ok' if allowed(d, 'egress') == want else 'bad')
" netpol-multi 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: restrict-ingress-egress egress must allow only TCP 3306 to role=db in zone=internal and UDP 53 to all pods of the same namespace"
  exit 1
fi

if ! k16s_saved_matches /opt/cks3-netpol/restrict-ingress-egress.yaml networkpolicy restrict-ingress-egress netpol-multi; then
  echo "FAIL: /opt/cks3-netpol/restrict-ingress-egress.yaml does not match the live NetworkPolicy restrict-ingress-egress"
  exit 1
fi

echo "PASS: zone labels set; restrict-ingress-egress policy has correct ingress (8080/dmz), egress (3306/internal), and DNS (UDP 53) rules"
