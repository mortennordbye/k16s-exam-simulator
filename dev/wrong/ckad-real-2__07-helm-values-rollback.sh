#!/usr/bin/env bash
# Wrong answer for ckad-real-2/07-helm-values-rollback: alpha gets only --set replicaCount=2 (values file
# not used), and beta is fixed with an upgrade (--set replicaCount=1), not a rollback.
# Expected: checks 2 (alpha values), 3 (alpha page shows welcome) and 4 (beta rollback) fail; 1, 5, 6 pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
echo gamma > /opt/course/7/release.txt
helm upgrade alpha /opt/course/7/charts/webpage -n charts --set replicaCount=2
helm upgrade beta /opt/course/7/charts/webpage -n charts --set replicaCount=1
kubectl -n charts rollout status deployment alpha --timeout=120s
kubectl -n charts rollout status deployment beta --timeout=120s
