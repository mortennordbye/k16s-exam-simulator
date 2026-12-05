#!/usr/bin/env bash
# Reference solution for cks-real-3/03-rbac-clusterrole-narrow
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl get clusterrolebinding secret-readers -o json | python3 -c '
import sys, json
b = json.load(sys.stdin)
for k in ("uid", "resourceVersion", "creationTimestamp", "managedFields"):
    b["metadata"].pop(k, None)
b["subjects"] = [s for s in b["subjects"] if not (s["kind"] == "ServiceAccount" and s["name"] == "report-exporter")]
json.dump(b, sys.stdout)' | kubectl replace -f -
kubectl -n billing create role stripe-key-reader --verb=get --resource=secrets --resource-name=stripe-api-key --dry-run=client -o yaml | kubectl apply -f -
kubectl -n billing create rolebinding stripe-key-reader --role=stripe-key-reader --serviceaccount=billing:report-exporter --dry-run=client -o yaml | kubectl apply -f -
SA=system:serviceaccount:billing:report-exporter
kubectl auth can-i get secrets/stripe-api-key -n billing --as=$SA
kubectl auth can-i get secrets/ledger-db-password -n billing --as=$SA
kubectl auth can-i list secrets -A --as=audit-bot
