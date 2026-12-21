#!/usr/bin/env bash
# Reference solution for ckad-real-1/17-netpol-labels
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=netpol-tiers
kubectl -n $NS wait --for=condition=Ready pod/frontend pod/backend pod/db --timeout=120s
kubectl -n $NS label pod frontend tier=web --overwrite
kubectl -n $NS label pod backend role=backend tier=api --overwrite
kubectl -n $NS label pod db role=db --overwrite
sleep 3
