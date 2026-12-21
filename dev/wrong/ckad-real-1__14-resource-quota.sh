#!/usr/bin/env bash
# Wrong answer for ckad-real-1/14-resource-quota: requests only, no limits. The quota also sets limits.cpu and
# limits.memory, so pods are still rejected. Expected: the limits and the 4-replicas checks fail.
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n quota-team set resources deployment worker -c worker --requests=cpu=200m,memory=256Mi
kubectl -n quota-team rollout status deployment worker --timeout=20s || true
