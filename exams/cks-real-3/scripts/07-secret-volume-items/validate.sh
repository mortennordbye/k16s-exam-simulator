#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
P=$(kubectl -n checkout get pod checkout-api -o json 2>/dev/null)
[[ -n "$P" ]] || P='{}'
py() { python3 -c "import sys,json; p=json.loads(sys.argv[1]); $1" "$P" >/dev/null 2>&1; }
F=/etc/checkout/creds/gateway.key

# Volumes that hold data of secret gateway-creds: (volume, list of (key, path, mode)).
SRC='
def gw_sources(p):
    out = []
    for v in p["spec"].get("volumes", []):
        if (v.get("secret") or {}).get("secretName") == "gateway-creds":
            out.append((v["name"], v["secret"].get("items"), v["secret"].get("defaultMode")))
        for s in (v.get("projected") or {}).get("sources", []):
            if (s.get("secret") or {}).get("name") == "gateway-creds":
                out.append((v["name"], s["secret"].get("items"), v["projected"].get("defaultMode")))
    return out
'

if ! py "
c=p['spec']['containers']
assert p['status']['phase']=='Running' and not p['metadata'].get('deletionTimestamp')
assert len(c)==1 and c[0]['image']=='busybox:1.37'
assert (c[0].get('command') or [])+(c[0].get('args') or [])==['sh','-c','sleep infinity']"; then
  echo "FAIL: pod checkout-api in namespace checkout must be Running with its image busybox:1.37 and command sh -c 'sleep infinity'"
  exit 1
fi

if ! py "
c=p['spec']['containers']
assert c
vals={'gw-live-4c1f9a7e2b','S3cr3t-9d2e71','whk-58ab0c33'}
for x in c+p['spec'].get('initContainers',[]):
    assert not any((e.get('valueFrom') or {}).get('secretKeyRef') for e in x.get('env',[]))
    assert not any(f.get('secretRef') for f in x.get('envFrom',[]))
    assert not any((e.get('value') or '') in vals for e in x.get('env',[]))"; then
  echo "FAIL: pod checkout-api still gets secret values through environment variables"
  exit 1
fi

V=$(kubectl -n checkout exec checkout-api -- cat "$F" 2>/dev/null)
if [[ "$V" != "gw-live-4c1f9a7e2b" ]]; then
  echo "FAIL: $F in pod checkout-api does not hold the value of key api-key of secret gateway-creds"
  exit 1
fi

if ! py "$SRC
src=gw_sources(p)
assert src
for name, items, mode in src:
    assert items and all(i['key']=='api-key' for i in items)"; then
  echo "FAIL: pod checkout-api must get only key api-key of secret gateway-creds, no other keys"
  exit 1
fi

if ! py "$SRC
src=gw_sources(p)
assert src
for name, items, mode in src:
    for i in items or [{}]:
        assert i.get('mode', mode if mode is not None else 0o644)==0o400"; then
  echo "FAIL: the file with key api-key in pod checkout-api must have mode 0400"
  exit 1
fi

if ! py "
assert p['spec']['containers']
assert not any(v.get('projected') and any('serviceAccountToken' in s for s in v['projected'].get('sources',[]))
               for v in p['spec'].get('volumes',[]))"; then
  echo "FAIL: pod checkout-api still mounts a ServiceAccount token"
  exit 1
fi

echo "PASS: checkout-api reads only api-key from a 0400 file, with no secret env and no ServiceAccount token"
