#!/usr/bin/env bash
# Wrong answer for ckad-real-1/13-sa-rbac-logs: one rule from "kubectl create role" with two verbs and two
# resources (also allows get pods and list configmaps). Expected: only the least-privilege check fails.
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n observe create role monitor-role --verb=list --verb=get --resource=pods --resource=configmaps
kubectl -n observe create rolebinding monitor-rb --role=monitor-role --serviceaccount=observe:monitor-sa
kubectl -n observe set serviceaccount deployment pod-monitor monitor-sa
kubectl -n observe rollout status deployment pod-monitor --timeout=120s
