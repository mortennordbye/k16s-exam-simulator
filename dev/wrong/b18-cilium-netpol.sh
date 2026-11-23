#!/usr/bin/env bash
# Wrong answer for cks-bank/b18-cilium-netpol: backend-ingress has no toPorts, so frontend reaches backend on all ports
export KUBECONFIG=/etc/kubernetes/admin.conf
ssh cilium-cp bash -s <<'REMOTE'
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'YAML' | kubectl apply -f -
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata: {name: backend-ingress, namespace: team-blue}
spec:
  endpointSelector: {matchLabels: {app: backend}}
  ingress:
  - fromEndpoints: [{matchLabels: {app: frontend}}]
---
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata: {name: backend-deny-database, namespace: team-blue}
spec:
  endpointSelector: {matchLabels: {app: backend}}
  egress:
  - toEntities: [all]
  egressDeny:
  - toEndpoints: [{matchLabels: {app: database}}]
---
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata: {name: frontend-deny-world, namespace: team-blue}
spec:
  endpointSelector: {matchLabels: {app: frontend}}
  enableDefaultDeny: {egress: false}
  egressDeny:
  - toEntities: [world]
YAML
sleep 5
REMOTE
