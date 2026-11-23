#!/usr/bin/env bash
# Wrong answer for cks/03-netpol-metadata: ipBlock and DNS peer in one rule, so the UDP 53 limit applies to all other egress too
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-netpol
cat > /opt/cks-netpol/block-metadata.yaml <<'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: block-metadata, namespace: netpol-metadata}
spec:
  podSelector: {}
  policyTypes: [Egress]
  egress:
  - to:
    - ipBlock: {cidr: 0.0.0.0/0, except: [169.254.169.254/32]}
    - namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: kube-system}}
    ports: [{protocol: UDP, port: 53}]
EOF
kubectl apply -f /opt/cks-netpol/block-metadata.yaml
