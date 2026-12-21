#!/usr/bin/env bash
set -o pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=portal
URL=http://127.0.0.1:30080

ING=$(kubectl -n $NS get ingress portal -o json 2>/dev/null)
[[ -n "$ING" ]] || ING='{}'
# ipy 'asserts': PATHS = set of (host, path, pathType, service, port) from all rules, DB = default backend service.
ipy() { python3 -c '
import sys, json
I = json.loads(sys.argv[1]); S = I.get("spec") or {}
PATHS = set()
for r in S.get("rules") or []:
    for p in (r.get("http") or {}).get("paths") or []:
        svc = (p.get("backend") or {}).get("service") or {}
        port = svc.get("port") or {}
        PATHS.add((r.get("host"), p.get("path"), p.get("pathType"), svc.get("name"), port.get("number") or port.get("name")))
DB = (S.get("defaultBackend") or {}).get("service") or {}
CLS = S.get("ingressClassName") or (I["metadata"].get("annotations") or {}).get("kubernetes.io/ingress.class")
'"$1" "$ING" >/dev/null 2>&1; }

if ! ipy '
assert CLS == "traefik"
assert ("docs.ckad.local", "/guide", "Prefix", "docs", 80) in PATHS'; then
  echo "FAIL: Ingress portal (IngressClass traefik) must send host docs.ckad.local path /guide with pathType Prefix to Service docs port 80"
  exit 1
fi

if ! ipy '
assert ("status.ckad.local", "/", "Prefix", "status", 8080) in PATHS'; then
  echo "FAIL: Ingress portal must send host status.ckad.local path / with pathType Prefix to Service status port 8080"
  exit 1
fi

if ! ipy '
assert DB.get("name") == "fallback" and (DB.get("port") or {}).get("number") == 80'; then
  echo "FAIL: Ingress portal must have the default backend Service fallback port 80"
  exit 1
fi

get() { curl -s -m 3 -H "Host: $1" "$URL$2" 2>/dev/null; }
# Traefik needs a moment to load a changed Ingress: wait up to about 12 s for the three answers.
if ipy 'assert PATHS'; then
  for _ in 1 2 3 4 5 6; do
    [[ $SECONDS -lt 20 ]] || break
    grep -q 'DOCS page' <<< "$(get docs.ckad.local /guide/intro)" &&
      grep -q 'STATUS page' <<< "$(get status.ckad.local /)" &&
      grep -q 'FALLBACK page' <<< "$(get nothing.ckad.local /)" && break
    sleep 2
  done
fi

R1=$(get docs.ckad.local /guide); R2=$(get docs.ckad.local /guide/intro)
if ! { grep -q 'DOCS page of portal, path /guide$' <<< "$R1" && grep -q 'DOCS page of portal, path /guide/intro$' <<< "$R2"; }; then
  echo "FAIL: curl -H 'Host: docs.ckad.local' http://<node>:30080/guide and /guide/intro do not both return the docs page"
  exit 1
fi

R3=$(get status.ckad.local /); R4=$(get status.ckad.local /health)
if ! { grep -q 'STATUS page' <<< "$R3" && grep -q 'STATUS page of portal, path /health$' <<< "$R4"; }; then
  echo "FAIL: curl -H 'Host: status.ckad.local' http://<node>:30080/ and /health do not both return the status page"
  exit 1
fi

R5=$(get nothing.ckad.local /); R6=$(get docs.ckad.local /other)
if ! { grep -q 'FALLBACK page' <<< "$R5" && grep -q 'FALLBACK page' <<< "$R6"; }; then
  echo "FAIL: requests that match no rule (an unknown host, or docs.ckad.local/other) do not return the fallback page"
  exit 1
fi

SVC=$(kubectl -n $NS get service docs status fallback -o json 2>/dev/null)
[[ -n "$SVC" ]] || SVC='{"items":[]}'
if ! python3 -c '
import sys, json
got = {}
for s in json.loads(sys.argv[1])["items"]:
    got[s["metadata"]["name"]] = (s["spec"].get("selector"), [(p["port"], p.get("targetPort")) for p in s["spec"]["ports"]])
assert got == {"docs": ({"app": "docs"}, [(80, 80)]), "status": ({"app": "status"}, [(8080, 80)]),
               "fallback": ({"app": "fallback"}, [(80, 80)])}
' "$SVC" 2>/dev/null; then
  echo "FAIL: Services docs, status and fallback must not change (selector and ports)"
  exit 1
fi

echo "PASS: Ingress portal routes docs.ckad.local/guide/*, status.ckad.local and the default backend fallback through Traefik"
