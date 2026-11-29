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

kubectl get networkpolicy deny-all-egress -n netpol-external -o json >/dev/null 2>&1 || {
  echo "FAIL: NetworkPolicy deny-all-egress not found in namespace netpol-external"
  exit 1
}

NP=$(kubectl get networkpolicy allow-external-https -n netpol-external -o json 2>/dev/null) || {
  echo "FAIL: NetworkPolicy allow-external-https not found in namespace netpol-external"
  exit 1
}

FOUND_HTTPS=$(echo "$NP" | python3 -c "
import sys, json
d = json.load(sys.stdin)
for rule in d['spec'].get('egress', []):
    ports = [p.get('port') for p in rule.get('ports', [])]
    if 443 not in ports: continue
    for peer in rule.get('to', []):
        ib = peer.get('ipBlock', {})
        if ib.get('cidr') == '0.0.0.0/0':
            excepts = ib.get('except', [])
            if '169.254.169.254/32' in excepts and '10.10.0.0/16' in excepts:
                print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_HTTPS" != "ok" ]]; then
  echo "FAIL: no egress rule for TCP 443 to 0.0.0.0/0 with except 169.254.169.254/32 and 10.10.0.0/16"
  exit 1
fi

FOUND_DNS=$(echo "$NP" | python3 -c "
import sys, json
d = json.load(sys.stdin)
for rule in d['spec'].get('egress', []):
    for p in rule.get('ports', []):
        if p.get('port') == 53 and p.get('protocol', 'TCP') == 'UDP':
            print('ok'); sys.exit(0)
print('missing')
")
if [[ "$FOUND_DNS" != "ok" ]]; then
  echo "FAIL: no egress rule for UDP port 53 (DNS)"
  exit 1
fi

if [[ ! -f /opt/cks3-netpol/allow-external-https.yaml ]]; then
  echo "FAIL: /opt/cks3-netpol/allow-external-https.yaml not saved"
  exit 1
fi

R=$(kubectl get networkpolicy deny-all-egress -n netpol-external -o json 2>/dev/null | python3 -c "$NP_PY
print('ok' if selects(d) == S() and 'Egress' in types(d) and not allowed(d, 'egress') else 'bad')
" netpol-external 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: deny-all-egress must select all pods (podSelector {}), have policyType Egress and no egress rules"
  exit 1
fi

R=$(kubectl get networkpolicy allow-external-https -n netpol-external -o json 2>/dev/null | python3 -c "$NP_PY
print('ok' if selects(d) == S(('app', 'client')) else 'bad')
" netpol-external 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: allow-external-https podSelector must select exactly app=client"
  exit 1
fi

R=$(kubectl get networkpolicy allow-external-https -n netpol-external -o json 2>/dev/null | python3 -c "$NP_PY
print('ok' if 'Egress' in types(d) else 'bad')
" netpol-external 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: allow-external-https policyTypes does not include Egress"
  exit 1
fi

R=$(kubectl get networkpolicy allow-external-https -n netpol-external -o json 2>/dev/null | python3 -c "$NP_PY
ok = any(p[0] == 'ip' and p[1] == '0.0.0.0/0' and {'169.254.169.254/32', '10.10.0.0/16'} <= set(p[2]) and port == ('TCP', 443)
         for p, port in allowed(d, 'egress'))
print('ok' if ok else 'bad')
" netpol-external 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: the 0.0.0.0/0 rule (with both excepts) is not bound to protocol TCP port 443"
  exit 1
fi

R=$(kubectl get networkpolicy allow-external-https -n netpol-external -o json 2>/dev/null | python3 -c "$NP_PY
import ipaddress
blocked = [ipaddress.ip_network('169.254.169.254/32'), ipaddress.ip_network('10.10.0.0/16')]
ok = True
for p, port in allowed(d, 'egress'):
    if p[0] == 'any':
        ok = False
    if p[0] == 'ip':
        net = ipaddress.ip_network(p[1], strict=False)
        exc = [ipaddress.ip_network(e, strict=False) for e in p[2]]
        for b in blocked:
            if b.version == net.version and net.overlaps(b) and not any(e.version == b.version and b.subnet_of(e) for e in exc):
                ok = False
print('ok' if ok else 'bad')
" netpol-external 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: a rule in allow-external-https still opens 169.254.169.254/32 or 10.10.0.0/16 (rule with no 'to', or an ipBlock without the excepts)"
  exit 1
fi

R=$(kubectl get networkpolicy allow-external-https -n netpol-external -o json 2>/dev/null | python3 -c "
import sys, json, subprocess
d = json.load(sys.stdin)
nss = json.loads(subprocess.check_output(['kubectl', 'get', 'namespaces', '-o', 'json']))['items']
def match(sel, labels):
    for k, v in (sel.get('matchLabels') or {}).items():
        if labels.get(k) != v:
            return False
    for e in sel.get('matchExpressions') or []:
        op, k, vals = e.get('operator'), e.get('key'), e.get('values') or []
        if op == 'In' and labels.get(k) not in vals: return False
        if op == 'NotIn' and k in labels and labels[k] in vals: return False
        if op == 'Exists' and k not in labels: return False
        if op == 'DoesNotExist' and k in labels: return False
    return True
ok = False
for r in d.get('spec', {}).get('egress') or []:
    if not any(p.get('port') == 53 and (p.get('protocol') or 'TCP') == 'UDP' for p in r.get('ports') or []):
        continue
    for peer in r.get('to') or []:
        sel = peer.get('namespaceSelector')
        if sel is None or 'ipBlock' in peer:
            continue
        hit = {n['metadata']['name'] for n in nss if match(sel, n['metadata'].get('labels') or {})}
        if hit == {'kube-system'}:
            ok = True
print('ok' if ok else 'bad')
" 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: no egress rule allows UDP 53 to the kube-system namespace (namespaceSelector must select only kube-system)"
  exit 1
fi

if ! k16s_saved_matches /opt/cks3-netpol/allow-external-https.yaml networkpolicy allow-external-https netpol-external; then
  echo "FAIL: /opt/cks3-netpol/allow-external-https.yaml does not match the live NetworkPolicy allow-external-https"
  exit 1
fi

echo "PASS: deny-all-egress in place; allow-external-https permits TCP 443 (0.0.0.0/0 except metadata) and DNS UDP 53"
