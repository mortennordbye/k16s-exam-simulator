#!/usr/bin/env bash
set -o pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

API_IP=$(kubectl -n vault get service api -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
INTR_IP=$(kubectl -n outsiders get pod intruder -o jsonpath='{.status.podIP}' 2>/dev/null)
# reach NS POD IP: prints "ok" when the pod gets the nginx page from IP on port 80 (short timeouts).
reach() {
  local out
  [[ -n "$3" ]] || return 0
  out=$(timeout 8 kubectl -n "$1" exec "$2" -- wget -qO- -T 3 "http://$3/" 2>/dev/null)
  grep -qi 'welcome to nginx' <<< "$out" && echo ok
}
CA=$(reach partners client "$API_IP")
IA=$(reach outsiders intruder "$API_IP")
WA=$(reach vault worker "$API_IP")
WI=$(reach vault worker "$INTR_IP")
WD=""
if [[ -n "$API_IP" ]]; then
  DNS=$(timeout 10 kubectl -n vault exec worker -- nslookup api.vault.svc.cluster.local 2>/dev/null)
  # The answer line: "Address: <clusterIP>" (the server line ends in :53, so it does not match).
  grep -qE "Address:[[:space:]]*${API_IP//./\\.}([^0-9:]|\$)" <<< "$DNS" && WD=ok
fi

NP=$(kubectl -n vault get networkpolicies -o json 2>/dev/null)
[[ -n "$NP" ]] || NP='{"items":[]}'
NSL=$(kubectl get namespaces -o json 2>/dev/null)
[[ -n "$NSL" ]] || NSL='{"items":[]}'
# npy NAME 'asserts': P = spec of NetworkPolicy NAME in vault, match(sel, labels) = label selector test,
# NSS(sel) = the names of the live namespaces that a namespaceSelector selects.
npy() { python3 -c '
import sys, json
P = [p for p in json.loads(sys.argv[1])["items"] if p["metadata"]["name"] == sys.argv[2]][0]["spec"]
def match(sel, labels):
    for k, v in (sel.get("matchLabels") or {}).items():
        if labels.get(k) != v:
            return False
    for e in sel.get("matchExpressions") or []:
        k, op, vals = e["key"], e["operator"], e.get("values") or []
        if op == "In" and labels.get(k) not in vals: return False
        if op == "NotIn" and k in labels and labels[k] in vals: return False
        if op == "Exists" and k not in labels: return False
        if op == "DoesNotExist" and k in labels: return False
    return True
NSS = lambda sel: {n["metadata"]["name"] for n in json.loads(sys.argv[3])["items"] if match(sel, n["metadata"].get("labels") or {})}
'"$2" "$NP" "$1" "$NSL" >/dev/null 2>&1; }

if ! npy api-ingress '
assert P["podSelector"].get("matchLabels") == {"app": "api"} and not P["podSelector"].get("matchExpressions")
assert "Ingress" in (P.get("policyTypes") or [])
rules = P.get("ingress") or []
assert rules
for r in rules:
    ports = r.get("ports") or []
    assert ports and all(p.get("protocol", "TCP") == "TCP" and p.get("port") in (80, "80") and not p.get("endPort") for p in ports)
    # The allowed peers are exact: all pods of namespace partners (no podSelector restriction), or pods
    # app=worker of vault (no namespaceSelector, or one that selects only vault). No ipBlock, no podSelector {}.
    peers = r.get("from") or []
    assert peers
    for f in peers:
        assert set(f) <= {"namespaceSelector", "podSelector"}
        ns, pod = f.get("namespaceSelector"), f.get("podSelector")
        all_pods = pod is None or (not pod.get("matchLabels") and not pod.get("matchExpressions"))
        worker = pod is not None and match(pod, {"app": "worker"}) and not match(pod, {"app": "api"}) and not match(pod, {})
        if ns is not None and all_pods:
            assert NSS(ns) == {"partners"}
        else:
            assert worker and (ns is None or NSS(ns) == {"vault"})'; then
  echo "FAIL: NetworkPolicy api-ingress in vault must select pods app=api, have policyType Ingress, allow only TCP port 80 and allow only these peers: all pods of namespace partners, pods app=worker of vault"
  exit 1
fi

if ! npy worker-egress '
assert P["podSelector"].get("matchLabels") == {"app": "worker"} and not P["podSelector"].get("matchExpressions")
assert "Egress" in (P.get("policyTypes") or []) and P.get("egress")'; then
  echo "FAIL: NetworkPolicy worker-egress in vault must select pods app=worker and have policyType Egress with egress rules"
  exit 1
fi

if [[ "$CA" != "ok" ]]; then
  echo "FAIL: pod client in namespace partners cannot reach Service api in vault on port 80"
  exit 1
fi

# Only counts when api still answers an allowed client: blocking everyone is not the goal.
if [[ "$IA" == "ok" || ( "$CA" != "ok" && "$WA" != "ok" ) ]]; then
  echo "FAIL: pod intruder in namespace outsiders must not reach api (while allowed clients can)"
  exit 1
fi

if [[ "$WA" != "ok" ]]; then
  echo "FAIL: pod worker in vault cannot reach Service api on port 80"
  exit 1
fi

if [[ "$WD" != "ok" ]]; then
  echo "FAIL: pod worker in vault cannot resolve api.vault.svc.cluster.local (DNS)"
  exit 1
fi

# Only counts when worker still has its allowed traffic (api or DNS).
if [[ "$WI" == "ok" || ( "$WA" != "ok" && "$WD" != "ok" ) ]]; then
  echo "FAIL: pod worker must not reach other pods (intruder in outsiders on port 80) while its allowed traffic works"
  exit 1
fi

WANT=$(cat /var/lib/k16s-ckad/m2-17-default-deny.sha256 2>/dev/null)
GOT=$(python3 -c '
import sys, json, hashlib
P = [p for p in json.loads(sys.argv[1])["items"] if p["metadata"]["name"] == "default-deny"][0]["spec"]
print(hashlib.sha256(json.dumps(P, sort_keys=True).encode()).hexdigest())' "$NP" 2>/dev/null)
OTHER=$(kubectl get networkpolicies -n partners -o name 2>/dev/null; kubectl get networkpolicies -n outsiders -o name 2>/dev/null)
LABELS=$(kubectl -n vault get pod worker -o jsonpath='{.metadata.labels.app}' 2>/dev/null)/$(kubectl -n partners get pod client -o jsonpath='{.metadata.labels.app}' 2>/dev/null)/$(kubectl -n outsiders get pod intruder -o jsonpath='{.metadata.labels.app}' 2>/dev/null)
if [[ -z "$WANT" || "$GOT" != "$WANT" || -n "$OTHER" || "$LABELS" != "worker/client/intruder" ]]; then
  echo "FAIL: NetworkPolicy default-deny must not change, partners and outsiders must have no NetworkPolicies, and pod labels must not change"
  exit 1
fi

echo "PASS: api accepts port 80 from partners and worker only; worker reaches only api and DNS"
