#!/usr/bin/env bash
# Reference solution for cks/01-netpol-web
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-netpol
cat > /opt/cks-netpol/web-ingress-allow.yaml <<'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: web-ingress-allow, namespace: netpol-web}
spec:
  podSelector: {matchLabels: {app: backend}}
  policyTypes: [Ingress]
  ingress:
  - from: [{podSelector: {matchLabels: {app: frontend}}}]
    ports: [{protocol: TCP, port: 8080}]
  - from: [{namespaceSelector: {matchLabels: {team: monitoring}}}]
    ports: [{protocol: TCP, port: 9100}]
EOF
kubectl apply -f /opt/cks-netpol/web-ingress-allow.yaml
