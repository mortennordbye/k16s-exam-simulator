#!/usr/bin/env bash
# Reference solution for cks/04-netpol-intra
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl apply -f - <<'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: intra-namespace-only, namespace: netpol-intra}
spec:
  podSelector: {}
  policyTypes: [Ingress]
  ingress:
  - from: [{namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: netpol-intra}}}]
EOF
