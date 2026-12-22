#!/usr/bin/env bash
# Wrong answer for ckad-real-2/08-kustomize-patch-generator: the overlay has the namespace and the patch
# (JSON 6902 form), but the ConfigMap is made with kubectl create, not with a configMapGenerator.
# Expected: checks 3 (generator) and 4 (live pod uses the generated ConfigMap) fail; 1, 2, 5 pass.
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
- target:
    kind: Deployment
    name: catalog
  patch: |-
    - op: replace
      path: /spec/template/spec/containers/0/resources/limits/memory
      value: 256Mi
EOF
kubectl -n kust-stage create configmap catalog-config --from-literal=MODE=staging
kubectl apply -k /opt/course/8/overlays/staging
kubectl -n kust-stage rollout status deployment catalog --timeout=120s
