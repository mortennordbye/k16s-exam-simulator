#!/usr/bin/env bash
# Wrong answer for cks-real-1/01-netpol-microseg: puts both peers and both ports in one egress rule (api:9100 and metrics:7000 also open)
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl apply -f - <<'Y'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: deny-all-ingress, namespace: netpol-internal}
spec:
  podSelector: {}
  policyTypes: [Ingress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: worker-egress-internal, namespace: netpol-internal}
spec:
  podSelector: {matchLabels: {role: worker}}
  policyTypes: [Egress]
  egress:
  - to:
    - podSelector: {matchLabels: {role: api}}
    - podSelector: {matchLabels: {role: metrics}}
    ports: [{protocol: TCP, port: 7000}, {protocol: TCP, port: 9100}]
Y
