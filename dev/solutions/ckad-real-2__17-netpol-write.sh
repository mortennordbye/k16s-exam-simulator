#!/usr/bin/env bash
# Reference solution for ckad-real-2/17-netpol-write
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n vault wait --for=condition=Available deployment/api --timeout=120s
kubectl -n vault wait --for=condition=Ready pod/worker --timeout=120s
kubectl -n partners wait --for=condition=Ready pod/client --timeout=120s
kubectl -n outsiders wait --for=condition=Ready pod/intruder --timeout=120s
cat <<'YAML' | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: api-ingress
  namespace: vault
spec:
  podSelector:
    matchLabels:
      app: api
  policyTypes:
  - Ingress
  ingress:
  - from:
    - namespaceSelector:
        matchLabels:
          kubernetes.io/metadata.name: partners
    - podSelector:
        matchLabels:
          app: worker
    ports:
    - protocol: TCP
      port: 80
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: worker-egress
  namespace: vault
spec:
  podSelector:
    matchLabels:
      app: worker
  policyTypes:
  - Egress
  egress:
  - to:
    - podSelector:
        matchLabels:
          app: api
    ports:
    - protocol: TCP
      port: 80
  - ports:
    - protocol: UDP
      port: 53
    - protocol: TCP
      port: 53
YAML
sleep 3
