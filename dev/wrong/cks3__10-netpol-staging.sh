#!/usr/bin/env bash
# Wrong answer for cks3/10-netpol-staging: both sources and all three ports in one ingress rule
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl label namespace ops-team team=ops --overwrite
mkdir -p /opt/cks3-netpol
cat > /opt/cks3-netpol/deny-ingress-all.yaml <<'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: deny-ingress-all
  namespace: netpol-staging
spec:
  podSelector: {}
  policyTypes:
  - Ingress
EOF
kubectl apply -f /opt/cks3-netpol/deny-ingress-all.yaml
cat > /opt/cks3-netpol/staging-allowlist.yaml <<'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: staging-allowlist
  namespace: netpol-staging
spec:
  podSelector:
    matchLabels:
      app: web
  policyTypes:
  - Ingress
  ingress:
  - from:
    - namespaceSelector:
        matchLabels:
          team: ops
    - ipBlock:
        cidr: 198.51.100.0/24
    ports:
    - protocol: TCP
      port: 8080
    - protocol: TCP
      port: 8443
    - protocol: TCP
      port: 443
EOF
kubectl apply -f /opt/cks3-netpol/staging-allowlist.yaml
