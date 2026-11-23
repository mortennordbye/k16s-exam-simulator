#!/usr/bin/env bash
# Wrong answer for cks/01-netpol-web: both peers in one rule, so both ports open to both sources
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
  - from:
    - podSelector: {matchLabels: {app: frontend}}
    - namespaceSelector: {matchLabels: {team: monitoring}}
    ports: [{protocol: TCP, port: 8080}, {protocol: TCP, port: 9100}]
EOF
kubectl apply -f /opt/cks-netpol/web-ingress-allow.yaml
