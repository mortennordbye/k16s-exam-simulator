#!/usr/bin/env bash
set -o pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=storefront
HOST=shop.ckad.local
URL=http://127.0.0.1:30080

ING=$(kubectl -n $NS get ingress shop-ingress -o json 2>/dev/null)
[[ -n "$ING" ]] || ING='{}'
# ipy 'asserts': PATHS = set of (host, path, pathType, service, port) from all rules.
ipy() { python3 -c '
import sys, json
I = json.loads(sys.argv[1]); S = I.get("spec") or {}
PATHS = set()
for r in S.get("rules") or []:
    for p in (r.get("http") or {}).get("paths") or []:
        svc = (p.get("backend") or {}).get("service") or {}
        port = svc.get("port") or {}
        PATHS.add((r.get("host"), p.get("path"), p.get("pathType"), svc.get("name"), port.get("number") or port.get("name")))
'"$1" "$ING" >/dev/null 2>&1; }

if ! ipy '
cls = S.get("ingressClassName") or (I["metadata"].get("annotations") or {}).get("kubernetes.io/ingress.class")
assert cls == "traefik"
assert PATHS and all(h == "shop.ckad.local" for h, *_ in PATHS)'; then
  echo "FAIL: Ingress shop-ingress in namespace storefront must use IngressClass traefik and host shop.ckad.local"
  exit 1
fi

if ! ipy '
assert ("shop.ckad.local", "/", "Prefix", "shop", 80) in PATHS'; then
  echo "FAIL: Ingress shop-ingress must send path / (pathType Prefix) to Service shop on port 80"
  exit 1
fi

if ! ipy '
assert ("shop.ckad.local", "/api", "Prefix", "api", 8080) in PATHS'; then
  echo "FAIL: Ingress shop-ingress must send path /api (pathType Prefix) to Service api on port 8080"
  exit 1
fi

get() { curl -s -m 3 -H "Host: $HOST" "$URL$1" 2>/dev/null; }
# Traefik needs a moment to load a new Ingress: wait up to about 12 s for both pages.
if [[ "$ING" != '{}' ]]; then
  for _ in 1 2 3 4 5 6; do
    grep -q 'SHOP front page' <<< "$(get /)" && grep -q 'storefront-api' <<< "$(get /api)" && break
    sleep 2
  done
fi
R1=$(get /); R2=$(get /cart)
if ! { grep -q 'SHOP front page' <<< "$R1" && grep -q 'SHOP front page' <<< "$R2"; }; then
  echo "FAIL: curl -H 'Host: shop.ckad.local' http://<node>:30080/ and /cart do not return the shop page"
  exit 1
fi

R3=$(get /api); R4=$(get /api/v1/items)
if ! { grep -q '"path": "/api"' <<< "$R3" && grep -q '"path": "/api/v1/items"' <<< "$R4"; }; then
  echo "FAIL: curl -H 'Host: shop.ckad.local' http://<node>:30080/api and /api/v1/items do not return the api page"
  exit 1
fi

SVC=$(kubectl -n $NS get service shop api -o json 2>/dev/null)
[[ -n "$SVC" ]] || SVC='{"items":[]}'
if ! python3 -c '
import sys, json
got = {}
for s in json.loads(sys.argv[1])["items"]:
    got[s["metadata"]["name"]] = (s["spec"].get("selector"), [(p["port"], p.get("targetPort")) for p in s["spec"]["ports"]])
assert got == {"shop": ({"app": "shop"}, [(80, 80)]), "api": ({"app": "api"}, [(8080, 80)])}
' "$SVC" 2>/dev/null; then
  echo "FAIL: Services shop and api must not change (selector and ports)"
  exit 1
fi

echo "PASS: shop-ingress routes shop.ckad.local / to shop:80 and /api to api:8080 through Traefik"
