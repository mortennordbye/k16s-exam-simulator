#!/usr/bin/env bash
# Wrong answer for cks3/09-netpol-prod: namespaceSelector and podSelector as two peers (OR) instead of one peer (AND)
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl label namespace prod-apps env=prod --overwrite
mkdir -p /opt/cks3-netpol
cat > /opt/cks3-netpol/payments-ingress-prod.yaml <<'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: payments-ingress-prod
  namespace: netpol-prod
spec:
  podSelector:
    matchLabels:
      app: payments
  policyTypes:
  - Ingress
  ingress:
  - from:
    - namespaceSelector:
        matchLabels:
          env: prod
    - podSelector:
        matchLabels:
          access: allowed
    ports:
    - protocol: TCP
      port: 9443
EOF
kubectl apply -f /opt/cks3-netpol/payments-ingress-prod.yaml
