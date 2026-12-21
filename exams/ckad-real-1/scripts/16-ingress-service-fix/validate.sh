#!/usr/bin/env bash
set -o pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=catalog-web

PODS=$(kubectl -n $NS get pods -l app=catalog -o json 2>/dev/null)
[[ -n "$PODS" ]] || PODS='{"items":[]}'
SVC=$(kubectl -n $NS get service catalog-svc -o json 2>/dev/null)
[[ -n "$SVC" ]] || SVC='{}'

# The ready endpoints of a Service must be exactly the ready catalog pods, on port 80.
EPCHECK='
import sys, json
pods = json.loads(sys.argv[1])["items"]; eps = json.loads(sys.argv[2])["items"]
want = {p["status"].get("podIP") for p in pods if not p["metadata"].get("deletionTimestamp")
        and any(c["type"] == "Ready" and c["status"] == "True" for c in p["status"].get("conditions") or [])}
got, ports = set(), set()
for s in eps:
    ports |= {p.get("port") for p in s.get("ports") or []}
    for e in s.get("endpoints") or []:
        if (e.get("conditions") or {}).get("ready"):
            got |= set(e.get("addresses") or [])
assert want and got == want and ports == {80}
'
EPS=$(kubectl -n $NS get endpointslices -l kubernetes.io/service-name=catalog-svc -o json 2>/dev/null)
[[ -n "$EPS" ]] || EPS='{"items":[]}'
if ! python3 -c "$EPCHECK" "$PODS" "$EPS" 2>/dev/null; then
  echo "FAIL: Service catalog-svc must select the catalog pods and send traffic to container port 80 (it has no matching endpoints)"
  exit 1
fi

ING=$(kubectl -n $NS get ingress catalog -o json 2>/dev/null)
[[ -n "$ING" ]] || ING='{}'
if ! python3 -c '
import sys, json
I = json.loads(sys.argv[1]); S = I["spec"]; svc = json.loads(sys.argv[2])["spec"]
assert S.get("ingressClassName") == "traefik"
ports = {p["port"] for p in svc["ports"]} | {p.get("name") for p in svc["ports"] if p.get("name")}
paths = [(r.get("host"), p) for r in S.get("rules") or [] for p in (r.get("http") or {}).get("paths") or []]
assert paths
for h, p in paths:
    b = p["backend"]["service"]
    assert h == "catalog.ckad.local" and b["name"] == "catalog-svc"
    assert (b["port"].get("number") or b["port"].get("name")) in ports
' "$ING" "$SVC" 2>/dev/null; then
  echo "FAIL: Ingress catalog (class traefik, host catalog.ckad.local) must send traffic to a port of Service catalog-svc"
  exit 1
fi

# Traefik needs a moment after a change: try for about 10 s.
WEB=""
for _ in 1 2 3 4 5; do
  WEB=$(curl -s -m 3 -H 'Host: catalog.ckad.local' http://127.0.0.1:30080/ 2>/dev/null)
  grep -q 'CATALOG page' <<< "$WEB" && break
  sleep 2
done
if ! grep -q 'CATALOG page' <<< "$WEB"; then
  echo "FAIL: curl -H 'Host: catalog.ckad.local' http://<node>:30080/ does not return the catalog page"
  exit 1
fi

NP=$(kubectl -n $NS get service catalog-np -o json 2>/dev/null)
[[ -n "$NP" ]] || NP='{}'
if ! python3 -c '
import sys, json
s = json.loads(sys.argv[1])["spec"]
assert s["type"] == "NodePort"
assert any(p["port"] == 80 and p.get("nodePort") == 30180 for p in s["ports"])
' "$NP" 2>/dev/null; then
  echo "FAIL: Service catalog-np must be of type NodePort with port 80 and nodePort 30180"
  exit 1
fi

NPWEB=$(curl -s -m 3 http://127.0.0.1:30180/ 2>/dev/null)
if ! grep -q 'CATALOG page' <<< "$NPWEB"; then
  echo "FAIL: curl http://<node>:30180/ does not return the catalog page"
  exit 1
fi

WANT=$(cat /var/lib/k16s-ckad/16-deployment.sha256 2>/dev/null)
GOT=$(kubectl -n $NS get deployment catalog -o json 2>/dev/null | python3 -c '
import sys, json, hashlib
s = json.load(sys.stdin)["spec"]
m = s["template"]["metadata"]
(m.get("annotations") or {}).pop("kubectl.kubernetes.io/restartedAt", None)
if not m.get("annotations"):
    m.pop("annotations", None)
print(hashlib.sha256(json.dumps([s["replicas"], s["selector"], s["template"]], sort_keys=True).encode()).hexdigest())' 2>/dev/null)
if [[ -z "$WANT" || "$GOT" != "$WANT" ]]; then
  echo "FAIL: deployment catalog must not change"
  exit 1
fi

echo "PASS: catalog is reachable through Ingress catalog and NodePort 30180"
