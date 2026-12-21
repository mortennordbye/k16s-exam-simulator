#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=nightly
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt: the CronJob, all Jobs and their pods.
kubectl -n $NS delete cronjob --all --ignore-not-found >/dev/null
kubectl -n $NS delete job --all --ignore-not-found --timeout=60s >/dev/null
kubectl -n $NS delete pods --all --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
echo "Environment ready: namespace nightly exists, no CronJob and no Job in it"
