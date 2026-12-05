#!/usr/bin/env bash
# Alternative valid answer for cks-real-1/01-netpol-microseg: every selector
# of worker-egress-internal uses matchExpressions (key In [one value]).
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl apply -f - <<'YAML'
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
  podSelector:
    matchExpressions: [{key: role, operator: In, values: [worker]}]
  policyTypes: [Egress]
  egress:
  - to:
    - podSelector:
        matchExpressions: [{key: role, operator: In, values: [api]}]
    ports: [{protocol: TCP, port: 7000}]
  - to:
    - podSelector:
        matchExpressions: [{key: role, operator: In, values: [metrics]}]
    ports: [{protocol: TCP, port: 9100}]
YAML
