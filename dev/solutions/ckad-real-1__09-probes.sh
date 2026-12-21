#!/usr/bin/env bash
# Reference solution for ckad-real-1/09-probes
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n health patch deployment status-page --type=json -p '[
  {"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe",
   "value":{"httpGet":{"path":"/healthz","port":80},"periodSeconds":5}},
  {"op":"add","path":"/spec/template/spec/containers/0/livenessProbe",
   "value":{"tcpSocket":{"port":80},"initialDelaySeconds":10}}]'
kubectl -n health rollout status deployment status-page --timeout=120s
