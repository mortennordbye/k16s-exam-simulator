#!/usr/bin/env bash
# Wrong answer for cks-bank/b09-rbac-serviceaccount: one rule gives all six verbs on deployments and pods, so deployer can create pods
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl delete clusterrolebinding deployer-admin --ignore-not-found
kubectl -n ci delete role deployer-role --ignore-not-found
kubectl -n ci delete rolebinding deployer-rb --ignore-not-found
kubectl -n ci create role deployer-role --verb=get,list,watch,create,update,patch --resource=deployments.apps,pods
kubectl -n ci create rolebinding deployer-rb --role=deployer-role --serviceaccount=ci:deployer
kubectl -n ci patch deployment ci-runner -p '{"spec":{"template":{"spec":{"automountServiceAccountToken":false}}}}'
kubectl -n ci rollout status deployment ci-runner --timeout=60s
