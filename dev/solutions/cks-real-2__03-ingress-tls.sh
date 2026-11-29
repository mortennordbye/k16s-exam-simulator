#!/usr/bin/env bash
# Reference solution for cks-real-2/03-ingress-tls
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n shop create secret tls shop-tls --cert=/opt/cks-ingress/shop.crt --key=/opt/cks-ingress/shop.key --dry-run=client -o yaml | kubectl apply -f -
kubectl -n shop create ingress shop-ingress --class=nginx --rule="shop.k16s.local/*=shop-svc:80,tls=shop-tls" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n shop get ingress shop-ingress -o yaml
