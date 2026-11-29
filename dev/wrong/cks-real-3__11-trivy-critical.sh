#!/usr/bin/env bash
# Wrong answer for cks-real-3/11-trivy-critical: guesses from pod names, deletes web and cache but misses proxy (httpd:2.4.39 has CRITICAL findings)
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n scan delete pod web cache --now --ignore-not-found
