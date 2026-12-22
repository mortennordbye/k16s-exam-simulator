#!/usr/bin/env bash
# Reference solution for ckad-real-2/07-helm-values-rollback
export KUBECONFIG=/etc/kubernetes/admin.conf
for r in alpha beta gamma; do
  if helm get values $r -n charts -o json | grep -q '"message":"maintenance"'; then
    echo $r > /opt/course/7/release.txt
  fi
done
chown candidate:candidate /opt/course/7/release.txt
helm upgrade alpha /opt/course/7/charts/webpage -n charts -f /opt/course/7/values-prod.yaml
helm rollback beta 1 -n charts
kubectl -n charts rollout status deployment alpha --timeout=120s
kubectl -n charts rollout status deployment beta --timeout=120s
