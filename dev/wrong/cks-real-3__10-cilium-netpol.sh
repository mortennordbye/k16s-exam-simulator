#!/usr/bin/env bash
# Wrong answer for cks-real-3/10-cilium-netpol: backend-deny-database has only egressDeny, which turns on default deny and also blocks backend to other
export KUBECONFIG=/etc/kubernetes/admin.conf
ssh cilium-cp bash -s <<'EOS'
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'Y' | kubectl apply -f -
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata:
  name: backend-ingress
  namespace: team-blue
spec:
  endpointSelector:
    matchLabels:
      app: backend
  ingress:
  - fromEndpoints:
    - matchLabels:
        app: frontend
    toPorts:
    - ports:
      - port: "80"
        protocol: TCP
---
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata:
  name: backend-deny-database
  namespace: team-blue
spec:
  endpointSelector:
    matchLabels:
      app: backend
  egressDeny:
  - toEndpoints:
    - matchLabels:
        app: database
---
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata:
  name: frontend-deny-world
  namespace: team-blue
spec:
  endpointSelector:
    matchLabels:
      app: frontend
  enableDefaultDeny:
    egress: false
  egressDeny:
  - toEntities:
    - world
Y
kubectl -n team-blue get ciliumnetworkpolicy
sleep 5
EOS
