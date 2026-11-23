#!/usr/bin/env bash
# Reference solution for cks2/05-netpol-matchexpr
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'YAML' | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: backend-allow-tier
  namespace: netpol-expressions
spec:
  podSelector:
    matchLabels:
      app: backend
  policyTypes:
  - Ingress
  ingress:
  - from:
    - podSelector:
        matchExpressions:
        - key: tier
          operator: In
          values:
          - frontend
          - api
    ports:
    - protocol: TCP
      port: 8080
YAML
