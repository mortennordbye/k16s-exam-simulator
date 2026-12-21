#!/usr/bin/env bash
# Reference solution for ckad-real-1/07-helm-releases
export KUBECONFIG=/etc/kubernetes/admin.conf
helm uninstall webapp-old -n releases --wait
helm upgrade webapp /opt/course/7/charts/webapp-0.2.0.tgz -n releases --set replicaCount=2
helm install api /opt/course/7/charts/webapp -n releases --set service.type=NodePort
kubectl -n releases rollout status deployment webapp --timeout=120s
kubectl -n releases rollout status deployment api --timeout=120s
