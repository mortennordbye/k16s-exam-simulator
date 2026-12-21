#!/usr/bin/env bash
# Reference solution for ckad-real-1/06-kustomize-overlay
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/course/6/overlays/prod
cat > /opt/course/6/overlays/prod/kustomization.yaml <<'EOF'
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
- ../../base
namespace: kust-prod
replicas:
- name: shop
  count: 3
images:
- name: nginx
  newTag: 1.27-alpine
labels:
- pairs:
    env: prod
EOF
chown -R candidate:candidate /opt/course/6/overlays
kubectl kustomize /opt/course/6/overlays/prod
kubectl apply -k /opt/course/6/overlays/prod
kubectl -n kust-prod rollout status deployment shop --timeout=120s
