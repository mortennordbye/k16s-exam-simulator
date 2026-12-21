#!/usr/bin/env bash
# Reference solution for ckad-real-1/14-resource-quota
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n quota-team set resources deployment worker -c worker \
  --requests=cpu=200m,memory=256Mi --limits=cpu=400m,memory=512Mi
kubectl -n quota-team rollout status deployment worker --timeout=180s
