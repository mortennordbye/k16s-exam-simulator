#!/usr/bin/env bash
# Wrong answer for cks2/04-netpol-proxy: policyTypes lists only Ingress, so the egress rule has no effect
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl label namespace edge team=edge --overwrite
cat <<'YAML' | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: proxy-lockdown
  namespace: netpol-proxy
spec:
  podSelector:
    matchLabels:
      app: proxy
  policyTypes:
  - Ingress
  ingress:
  - from:
    - namespaceSelector:
        matchLabels:
          team: edge
    ports:
    - protocol: TCP
      port: 3128
  egress:
  - to:
    - ipBlock:
        cidr: 10.20.0.0/16
    ports:
    - protocol: TCP
      port: 443
YAML
