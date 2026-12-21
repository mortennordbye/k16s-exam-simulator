#!/usr/bin/env bash
# Wrong answer for ckad-real-1/07-helm-releases: webapp is uninstalled and installed again from the
# .tgz (history starts at 0.2.0), and api gets NodePort by a kubectl patch, not by the value.
# Expected: the api check and the webapp guard fail.
export KUBECONFIG=/etc/kubernetes/admin.conf
helm uninstall webapp-old -n releases --wait
helm uninstall webapp -n releases --wait
helm install webapp /opt/course/7/charts/webapp-0.2.0.tgz -n releases --set replicaCount=2
helm install api /opt/course/7/charts/webapp -n releases
kubectl -n releases patch service api -p '{"spec":{"type":"NodePort"}}'
kubectl -n releases rollout status deployment webapp --timeout=120s
kubectl -n releases rollout status deployment api --timeout=120s
