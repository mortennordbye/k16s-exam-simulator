#!/usr/bin/env bash
# Wrong answer for ckad-real-2/17-netpol-write: in api-ingress, namespaceSelector and podSelector are in ONE
# from item (AND: only pods app=worker in namespace partners). worker-egress is right.
# Expected: 1, 3, 4, 5 (peer partners with a podSelector; client blocked; intruder check needs an allowed
# client; worker blocked at api). 2, 6, 7, 8 pass.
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
      podSelector:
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
