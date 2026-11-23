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

NS_LABEL=$(kubectl get namespace ops-team -o jsonpath='{.metadata.labels.team}' 2>/dev/null)
if [[ "$NS_LABEL" != "ops" ]]; then
  echo "FAIL: namespace ops-team does not have label team=ops (got: '$NS_LABEL')"
  exit 1
fi

kubectl get networkpolicy deny-ingress-all -n netpol-staging -o json >/dev/null 2>&1 || {
  echo "FAIL: NetworkPolicy deny-ingress-all not found in namespace netpol-staging"
  exit 1
}

NP=$(kubectl get networkpolicy staging-allowlist -n netpol-staging -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy staging-allowlist not found in namespace netpol-staging"
  exit 1
}

FOUND_8080=$(echo "$NP" | python3 -c "
import sys, json
ml = lambda s: dict(list((s or {}).get('matchLabels', {}).items()) + [(e['key'], e['values'][0]) for e in (s or {}).get('matchExpressions', []) if e.get('operator') == 'In' and len(e.get('values', [])) == 1])
d = json.load(sys.stdin)
for rule in d['spec'].get('ingress', []):
    ports = [p.get('port') for p in rule.get('ports', [])]
    if 8080 in ports:
        for peer in rule.get('from', []):
            ns = ml(peer.get('namespaceSelector'))
            if ns.get('team') == 'ops':
                print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_8080" != "ok" ]]; then
  echo "FAIL: no ingress rule allows port 8080 from namespaceSelector team=ops"
  exit 1
fi

FOUND_8443=$(echo "$NP" | python3 -c "
import sys, json
ml = lambda s: dict(list((s or {}).get('matchLabels', {}).items()) + [(e['key'], e['values'][0]) for e in (s or {}).get('matchExpressions', []) if e.get('operator') == 'In' and len(e.get('values', [])) == 1])
d = json.load(sys.stdin)
for rule in d['spec'].get('ingress', []):
    ports = [p.get('port') for p in rule.get('ports', [])]
    if 8443 in ports:
        for peer in rule.get('from', []):
            ns = ml(peer.get('namespaceSelector'))
            if ns.get('team') == 'ops':
                print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_8443" != "ok" ]]; then
  echo "FAIL: no ingress rule allows port 8443 from namespaceSelector team=ops"
  exit 1
fi

FOUND_CIDR=$(echo "$NP" | python3 -c "
import sys, json
ml = lambda s: dict(list((s or {}).get('matchLabels', {}).items()) + [(e['key'], e['values'][0]) for e in (s or {}).get('matchExpressions', []) if e.get('operator') == 'In' and len(e.get('values', [])) == 1])
d = json.load(sys.stdin)
for rule in d['spec'].get('ingress', []):
    ports = [p.get('port') for p in rule.get('ports', [])]
    if 443 in ports:
        for peer in rule.get('from', []):
            cidr = peer.get('ipBlock', {}).get('cidr', '')
            if '198.51.100.0/24' in cidr:
                print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_CIDR" != "ok" ]]; then
  echo "FAIL: no ingress rule allows port 443 from CIDR 198.51.100.0/24"
  exit 1
fi

if [[ ! -f /opt/cks3-netpol/staging-allowlist.yaml ]]; then
  echo "FAIL: /opt/cks3-netpol/staging-allowlist.yaml not saved"
  exit 1
fi

R=$(kubectl get networkpolicy deny-ingress-all -n netpol-staging -o json 2>/dev/null | python3 -c "$NP_PY
print('ok' if selects(d) == S() and 'Ingress' in types(d) and not allowed(d, 'ingress') else 'bad')
" netpol-staging 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: deny-ingress-all must select all pods (podSelector {}), have policyType Ingress and no ingress rules"
  exit 1
fi

R=$(kubectl get networkpolicy staging-allowlist -n netpol-staging -o json 2>/dev/null | python3 -c "$NP_PY
print('ok' if selects(d) == S(('app', 'web')) else 'bad')
" netpol-staging 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: staging-allowlist podSelector must select exactly app=web"
  exit 1
fi

R=$(kubectl get networkpolicy staging-allowlist -n netpol-staging -o json 2>/dev/null | python3 -c "$NP_PY
print('ok' if 'Ingress' in types(d) else 'bad')
" netpol-staging 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: staging-allowlist policyTypes does not include Ingress"
  exit 1
fi

R=$(kubectl get networkpolicy staging-allowlist -n netpol-staging -o json 2>/dev/null | python3 -c "$NP_PY
ops = ('ns', S(('team', 'ops')), S())
cidr = ('ip', '198.51.100.0/24', ())
want = {(ops, ('TCP', 8080)), (ops, ('TCP', 8443)), (cidr, ('TCP', 443))}
print('ok' if allowed(d, 'ingress') == want else 'bad')
" netpol-staging 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: staging-allowlist must allow exactly team=ops on TCP 8080+8443 and 198.51.100.0/24 on TCP 443 (ports bound to the wrong source, or extra access)"
  exit 1
fi

if ! k16s_saved_matches /opt/cks3-netpol/staging-allowlist.yaml networkpolicy staging-allowlist netpol-staging; then
  echo "FAIL: /opt/cks3-netpol/staging-allowlist.yaml does not match the live NetworkPolicy staging-allowlist"
  exit 1
fi

echo "PASS: staging-allowlist allows ops-team ports 8080/8443 and CIDR 198.51.100.0/24 port 443; default-deny in place"
