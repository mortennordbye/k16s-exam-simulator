#!/usr/bin/env bash
# Wrong answer for cks-real-1/14-falco-find-pod: writes the deployment name (finance/reporter) instead of the full pod name
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-falco
echo "finance/reporter" > /opt/cks-falco/suspicious-pod.txt
kubectl -n finance scale deployment reporter --replicas=0
kubectl -n finance wait --for=delete pod -l app=reporter --timeout=90s
