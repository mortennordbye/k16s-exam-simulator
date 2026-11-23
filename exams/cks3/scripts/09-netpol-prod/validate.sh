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

NS_LABEL=$(kubectl get namespace prod-apps -o jsonpath='{.metadata.labels.env}' 2>/dev/null)
if [[ "$NS_LABEL" != "prod" ]]; then
  echo "FAIL: namespace prod-apps does not have label env=prod (got: '$NS_LABEL')"
  exit 1
fi

NP=$(kubectl get networkpolicy payments-ingress-prod -n netpol-prod -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy payments-ingress-prod not found in namespace netpol-prod"
  exit 1
}

PS=$(echo "$NP" | python3 -c "import sys,json; d=json.load(sys.stdin); ml = lambda s: dict(list((s or {}).get('matchLabels', {}).items()) + [(e['key'], e['values'][0]) for e in (s or {}).get('matchExpressions', []) if e.get('operator') == 'In' and len(e.get('values', [])) == 1]); print(ml(d['spec'].get('podSelector')).get('app',''))")
if [[ "$PS" != "payments" ]]; then
  echo "FAIL: podSelector does not target app=payments (got: $PS)"
  exit 1
fi

FOUND=$(echo "$NP" | python3 -c "
import sys, json
ml = lambda s: dict(list((s or {}).get('matchLabels', {}).items()) + [(e['key'], e['values'][0]) for e in (s or {}).get('matchExpressions', []) if e.get('operator') == 'In' and len(e.get('values', [])) == 1])
d = json.load(sys.stdin)
for rule in d['spec'].get('ingress', []):
    ports = [p.get('port') for p in rule.get('ports', [])]
    if 9443 not in ports:
        continue
    for peer in rule.get('from', []):
        ns = ml(peer.get('namespaceSelector'))
        ps = ml(peer.get('podSelector'))
        if ns.get('env') == 'prod' and ps.get('access') == 'allowed':
            print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND" != "ok" ]]; then
  echo "FAIL: no ingress rule allows port 9443 from pods access=allowed in namespaces env=prod"
  exit 1
fi

if [[ ! -f /opt/cks3-netpol/payments-ingress-prod.yaml ]]; then
  echo "FAIL: /opt/cks3-netpol/payments-ingress-prod.yaml not saved"
  exit 1
fi

R=$(kubectl get networkpolicy payments-ingress-prod -n netpol-prod -o json 2>/dev/null | python3 -c "$NP_PY
print('ok' if selects(d) == S(('app', 'payments')) else 'bad')
" netpol-prod 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: payments-ingress-prod podSelector must select exactly app=payments"
  exit 1
fi

R=$(kubectl get networkpolicy payments-ingress-prod -n netpol-prod -o json 2>/dev/null | python3 -c "$NP_PY
print('ok' if 'Ingress' in types(d) else 'bad')
" netpol-prod 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: payments-ingress-prod policyTypes does not include Ingress"
  exit 1
fi

R=$(kubectl get networkpolicy payments-ingress-prod -n netpol-prod -o json 2>/dev/null | python3 -c "$NP_PY
want = {(('ns', S(('env', 'prod')), S(('access', 'allowed'))), ('TCP', 9443))}
print('ok' if allowed(d, 'ingress') == want else 'bad')
" netpol-prod 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: payments-ingress-prod allows more than TCP 9443 from access=allowed pods in env=prod namespaces (extra peer, port or protocol)"
  exit 1
fi

if ! k16s_saved_matches /opt/cks3-netpol/payments-ingress-prod.yaml networkpolicy payments-ingress-prod netpol-prod; then
  echo "FAIL: /opt/cks3-netpol/payments-ingress-prod.yaml does not match the live NetworkPolicy payments-ingress-prod"
  exit 1
fi

echo "PASS: prod-apps labelled; payments-ingress-prod allows port 9443 from access=allowed in env=prod namespaces only"
