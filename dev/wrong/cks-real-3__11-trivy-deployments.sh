#!/usr/bin/env bash
# Wrong answer for cks-real-3/11-trivy-deployments: scans only the first container of each deployment,
# so checkout (redis:5.0.0 in its second container) is missed in the scale-down and in the file
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-trivy
kubectl -n marketplace scale deployment gateway catalog-ui --replicas=0
printf 'catalog-ui\ngateway\n' > /opt/cks-trivy/critical-deployments.txt
