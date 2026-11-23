#!/usr/bin/env bash
# Wrong answer for cks-bank/b05-sbom-spdx: the SBOM is written in CycloneDX format, not SPDX JSON
export KUBECONFIG=/etc/kubernetes/admin.conf
export TRIVY_CACHE_DIR=/var/lib/trivy
mkdir -p /opt/cks-sbom
trivy image -q --format cyclonedx -o /opt/cks-sbom/nginx.spdx.json nginx:1.27-alpine
kubectl -n sbom delete deployment beta --ignore-not-found
