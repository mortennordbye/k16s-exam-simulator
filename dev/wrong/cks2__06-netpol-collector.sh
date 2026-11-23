#!/usr/bin/env bash
# Wrong answer for cks2/06-netpol-collector: ingress peer adds namespaceSelector {}, so role=shipper pods in every namespace get in
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl label namespace logging purpose=logging --overwrite
cat <<'YAML' | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: collector-lockdown
  namespace: netpol-logs
spec:
  podSelector:
    matchLabels:
      app: collector
  policyTypes:
  - Ingress
  - Egress
  ingress:
  - from:
    - namespaceSelector: {}
      podSelector:
        matchLabels:
          role: shipper
    ports:
    - protocol: TCP
      port: 5000
  egress:
  - to:
    - namespaceSelector:
        matchLabels:
          purpose: logging
    ports:
    - protocol: TCP
      port: 5044
    - protocol: TCP
      port: 9200
YAML
