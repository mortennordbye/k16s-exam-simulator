#!/usr/bin/env bash
# Wrong answer for ckad-real-1/15-ingress-create: kubectl create ingress without "*", so both paths are
# pathType Exact. Expected: the / path, /api path and both curl checks fail (/cart and /api/v1/items get 404).
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n storefront create ingress shop-ingress --class=traefik \
  --rule="shop.ckad.local/=shop:80" \
  --rule="shop.ckad.local/api=api:8080"
sleep 3
