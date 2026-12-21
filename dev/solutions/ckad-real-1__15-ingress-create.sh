#!/usr/bin/env bash
# Reference solution for ckad-real-1/15-ingress-create
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n storefront rollout status deployment shop --timeout=120s
kubectl -n storefront rollout status deployment api --timeout=120s
kubectl -n storefront create ingress shop-ingress --class=traefik \
  --rule="shop.ckad.local/*=shop:80" \
  --rule="shop.ckad.local/api*=api:8080"
sleep 3
curl -s -m 3 -H "Host: shop.ckad.local" http://127.0.0.1:30080/
curl -s -m 3 -H "Host: shop.ckad.local" http://127.0.0.1:30080/api/v1
