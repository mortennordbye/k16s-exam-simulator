#!/usr/bin/env bash
# Wrong answer for cks2/01-netpol-api-ingress: both peers and both ports in one ingress rule
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl label namespace ops-tools team=ops --overwrite
cat <<'YAML' | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: api-ingress
  namespace: netpol-cross
spec:
  podSelector:
    matchLabels:
      app: api
  policyTypes:
  - Ingress
  ingress:
  - from:
    - podSelector:
        matchLabels:
          role: frontend
    - namespaceSelector:
        matchLabels:
          team: ops
    ports:
    - protocol: TCP
      port: 8081
    - protocol: TCP
      port: 8443
YAML
