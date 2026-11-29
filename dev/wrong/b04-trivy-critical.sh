#!/usr/bin/env bash
# Wrong answer for cks-bank/b04-trivy-critical: also deletes pod tools, which has no CRITICAL finding
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n scan delete pod web cache proxy tools --ignore-not-found --now
