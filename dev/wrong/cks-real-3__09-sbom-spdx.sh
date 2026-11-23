#!/usr/bin/env bash
# Wrong answer for cks-real-3/09-sbom-spdx: searches only for the package name busybox, not the version, and deletes every match
export KUBECONFIG=/etc/kubernetes/admin.conf
export TRIVY_CACHE_DIR=/var/lib/trivy
mkdir -p /opt/cks-sbom
bom generate --image nginx:1.27-alpine --format json --output /opt/cks-sbom/nginx.spdx.json
W=$(mktemp -d)
for d in alpha beta gamma; do
  img=$(kubectl -n sbom get deploy $d -o jsonpath='{.spec.template.spec.containers[0].image}') || continue
  trivy image -q --format spdx-json -o $W/$d.json "$img"
  if grep -q '"name": "busybox"' $W/$d.json; then kubectl -n sbom delete deployment $d; fi
done
