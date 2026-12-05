#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
F=/opt/cks-cdx/redis.cdx.json
NS=catalog

if ! python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert d['bomFormat'] == 'CycloneDX' and d['specVersion']" "$F" 2>/dev/null; then
  echo "FAIL: $F is missing or is not a CycloneDX JSON document"
  exit 1
fi

if ! python3 - "$F" <<'PY' 2>/dev/null
import json, sys
d = json.load(open(sys.argv[1]))
n = d["metadata"]["component"]["name"]
assert n == "redis:5.0.0" or n.endswith("/redis:5.0.0")
PY
then
  echo "FAIL: the SBOM in $F is not of image redis:5.0.0"
  exit 1
fi

if ! python3 - "$F" <<'PY' 2>/dev/null
import json, sys
d = json.load(open(sys.argv[1]))
c = d.get("components", [])
assert len(c) > 50
assert any(x.get("type") == "operating-system" and x.get("name") == "debian" for x in c)
assert any(x.get("name") == "libc6" and x.get("version") for x in c)
PY
then
  echo "FAIL: the SBOM in $F does not list the operating system packages of redis:5.0.0"
  exit 1
fi

reps() { kubectl -n $NS get deployment "$1" -o jsonpath='{.spec.replicas}' 2>/dev/null; }
img() { kubectl -n $NS get deployment "$1" -o jsonpath='{.spec.template.spec.containers[*].image}' 2>/dev/null; }

if [[ "$(reps billing)" != "0" ]]; then
  echo "FAIL: deployment billing (alpine:3.18.6 contains libcrypto3 3.1.4-r5) must exist and be scaled to 0 replicas"
  exit 1
fi

if [[ "$(reps cart)" != "0" ]]; then
  echo "FAIL: deployment cart (alpine:3.19.1 contains libcrypto3 3.1.4-r5) must exist and be scaled to 0 replicas"
  exit 1
fi

if [[ "$(reps storefront)" != "1" || "$(img storefront)" != "nginx:1.27-alpine" ||
      "$(reps search)" != "1" || "$(img search)" != "alpine:3.20.3" ||
      "$(img billing)" != "alpine:3.18.6" || "$(img cart)" != "alpine:3.19.1" ]]; then
  echo "FAIL: deployments storefront and search must keep 1 replica, and no deployment may change its image"
  exit 1
fi

echo "PASS: CycloneDX SBOM of redis:5.0.0 saved and the deployments with libcrypto3 3.1.4-r5 are scaled to 0"
