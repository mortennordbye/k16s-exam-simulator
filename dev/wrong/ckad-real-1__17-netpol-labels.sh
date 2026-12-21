#!/usr/bin/env bash
# Wrong answer for ckad-real-1/17-netpol-labels: adds only the client labels (tier) and forgets the role labels
# that the allow policies select, so default-deny still blocks everything.
# Expected: the three connectivity checks fail; the policy guard passes.
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=netpol-tiers
kubectl -n $NS wait --for=condition=Ready pod/frontend pod/backend pod/db --timeout=120s
kubectl -n $NS label pod frontend tier=web --overwrite
kubectl -n $NS label pod backend tier=api --overwrite
sleep 3
