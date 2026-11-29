#!/usr/bin/env bash
# Wrong answer for cks-real-1/13-sbom-spdx: leaves out --format json, so bom writes SPDX tag-value instead of SPDX JSON
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-sbom
bom generate --image nginx:1.27-alpine --output /opt/cks-sbom/nginx.spdx.json
kubectl -n sbom delete deployment beta --ignore-not-found
