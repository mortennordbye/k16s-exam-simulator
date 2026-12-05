#!/usr/bin/env bash
# Wrong answer for cks-real-3/12-falco-find-writer: picks the pod that writes to /var/log
# from the pod specs (dispatcher, only appends) instead of the one Falco reports
export KUBECONFIG=/etc/kubernetes/admin.conf
POD=$(kubectl -n logistics get pods -l app=dispatcher -o jsonpath='{.items[0].metadata.name}')
mkdir -p /opt/cks-falco
printf 'namespace: logistics\npod: %s\n' "$POD" > /opt/cks-falco/log-tamper.txt
kubectl -n logistics scale deployment dispatcher --replicas=0
kubectl -n logistics wait --for=delete pod -l app=dispatcher --timeout=90s
