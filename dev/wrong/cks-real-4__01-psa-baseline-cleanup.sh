#!/usr/bin/env bash
# Wrong answer for cks-real-4/01-psa-baseline-cleanup: labels and deployment fixed, but the
# privileged pod debug is left running (enforce does not remove pods that already run)
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl label ns payments pod-security.kubernetes.io/enforce=baseline \
  pod-security.kubernetes.io/warn=restricted pod-security.kubernetes.io/audit=restricted --overwrite
kubectl -n payments patch deployment checkout --type=json -p '[
  {"op":"remove","path":"/spec/template/spec/hostPID"},
  {"op":"remove","path":"/spec/template/spec/containers/0/securityContext"}]'
kubectl -n payments rollout status deployment checkout --timeout=120s
