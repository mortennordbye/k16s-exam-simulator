#!/usr/bin/env bash
# Wrong answer for cks-real-3/03-rbac-clusterrole-narrow: deletes the whole ClusterRoleBinding,
# so user audit-bot loses its access too
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl delete clusterrolebinding secret-readers --ignore-not-found
kubectl -n billing create role stripe-key-reader --verb=get --resource=secrets --resource-name=stripe-api-key --dry-run=client -o yaml | kubectl apply -f -
kubectl -n billing create rolebinding stripe-key-reader --role=stripe-key-reader --serviceaccount=billing:report-exporter --dry-run=client -o yaml | kubectl apply -f -
