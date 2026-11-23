#!/usr/bin/env bash
# Wrong answer for cks/05-netpol-ssh: saved file is a draft without the except, it does not match the live policy
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-netpol
kubectl apply -f - <<'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: allow-ssh-office, namespace: netpol-ssh}
spec:
  podSelector: {}
  policyTypes: [Ingress]
  ingress:
  - from: [{ipBlock: {cidr: 203.0.113.0/24, except: [203.0.113.128/25]}}]
    ports: [{protocol: TCP, port: 22}]
EOF
cat > /opt/cks-netpol/allow-ssh-office.yaml <<'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: allow-ssh-office, namespace: netpol-ssh}
spec:
  podSelector: {}
  policyTypes: [Ingress]
  ingress:
  - from: [{ipBlock: {cidr: 203.0.113.0/24}}]
    ports: [{protocol: TCP, port: 22}]
EOF
