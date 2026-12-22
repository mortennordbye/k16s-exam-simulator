#!/usr/bin/env bash
# Reference solution for ckad-real-2/09-startup-probe
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n slowstart patch deployment legacy-app --type=json -p '[
  {"op":"add","path":"/spec/template/spec/containers/0/startupProbe",
   "value":{"exec":{"command":["cat","/tmp/healthy"]},"periodSeconds":10,"failureThreshold":12}}]'
kubectl -n slowstart rollout status deployment legacy-app --timeout=180s
