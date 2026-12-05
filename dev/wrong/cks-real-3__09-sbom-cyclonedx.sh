#!/usr/bin/env bash
# Wrong answer for cks-real-3/09-sbom-cyclonedx: SBOM written in SPDX JSON (bom), and only the first
# matching image is handled (cart); billing with the same libcrypto3 version keeps running
export KUBECONFIG=/etc/kubernetes/admin.conf
bom generate --image redis:5.0.0 --format json --output /opt/cks-cdx/redis.cdx.json
kubectl -n catalog scale deployment cart --replicas=0
