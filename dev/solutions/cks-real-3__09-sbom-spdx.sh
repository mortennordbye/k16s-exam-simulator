#!/usr/bin/env bash
# Reference solution for cks-real-3/09-sbom-spdx
export KUBECONFIG=/etc/kubernetes/admin.conf
export TRIVY_CACHE_DIR=/var/lib/trivy
mkdir -p /opt/cks-sbom
bom generate --image nginx:1.27-alpine --format json --output /opt/cks-sbom/nginx.spdx.json
grep spdxVersion /opt/cks-sbom/nginx.spdx.json
kubectl -n sbom get deploy -o wide
W=$(mktemp -d)
for d in alpha beta gamma; do
  img=$(kubectl -n sbom get deploy $d -o jsonpath='{.spec.template.spec.containers[0].image}') || continue
  trivy image -q --format spdx-json -o $W/$d.json "$img"
  if grep -q '1.36.1-r15' $W/$d.json; then echo "match: $d $img"; kubectl -n sbom delete deployment $d; fi
done
kubectl -n sbom get deploy
