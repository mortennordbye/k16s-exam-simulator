#!/usr/bin/env bash
# Wrong answer for cks-real-2/03-ingress-tls: rule without /*, so the path / gets pathType Exact instead of Prefix
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n shop create secret tls shop-tls --cert=/opt/cks-ingress/shop.crt --key=/opt/cks-ingress/shop.key --dry-run=client -o yaml | kubectl apply -f -
kubectl -n shop delete ingress shop-ingress --ignore-not-found
kubectl -n shop create ingress shop-ingress --class=nginx --rule="shop.k16s.local/=shop-svc:80,tls=shop-tls"
