#!/usr/bin/env bash
# Reference solution for cks/07-apparmor-deploy
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl patch deployment web-aa --type=json -p '[{"op":"add","path":"/spec/template/spec/containers/0/securityContext","value":{"appArmorProfile":{"type":"Localhost","localhostProfile":"k8s-no-proc-write"}}}]'
kubectl rollout status deployment web-aa --timeout=180s
mkdir -p /opt/cks-apparmor
kubectl get deployment web-aa -o yaml > /opt/cks-apparmor/web-aa.yaml
