#!/usr/bin/env bash
# Wrong answer for ckad-real-1/06-kustomize-overlay: the base is changed and applied, no overlay.
# Expected: the overlay checks and the base guard fail.
export KUBECONFIG=/etc/kubernetes/admin.conf
cd /opt/course/6/base
sed -i 's/replicas: 1/replicas: 3/; s#image: nginx:alpine#image: nginx:1.27-alpine#' *.yaml
kubectl apply -k /opt/course/6/base -n kust-prod
