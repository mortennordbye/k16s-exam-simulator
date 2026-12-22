#!/usr/bin/env bash
# Reference solution for ckad-real-2/08-kustomize-patch-generator
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/course/8/overlays/staging
cat > /opt/course/8/overlays/staging/kustomization.yaml <<'EOF'
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
- ../../base
namespace: kust-stage
patches:
- patch: |-
    apiVersion: apps/v1
    kind: Deployment
    metadata:
      name: catalog
    spec:
      template:
        spec:
          containers:
          - name: catalog
            resources:
              limits:
                memory: 256Mi
configMapGenerator:
- name: catalog-config
  literals:
  - MODE=staging
EOF
chown -R candidate:candidate /opt/course/8/overlays
kubectl kustomize /opt/course/8/overlays/staging
kubectl apply -k /opt/course/8/overlays/staging
kubectl -n kust-stage rollout status deployment catalog --timeout=120s
