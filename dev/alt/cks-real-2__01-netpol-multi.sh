#!/usr/bin/env bash
# Alternative valid answer for cks-real-2/01-netpol-multi: every pod and
# namespace selector uses matchExpressions (key In [one value]).
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl label namespace dmz zone=dmz --overwrite
kubectl label namespace internal zone=internal --overwrite
mkdir -p /opt/cks3-netpol
cat > /opt/cks3-netpol/restrict-ingress-egress.yaml <<'YAML'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: restrict-ingress-egress
  namespace: netpol-multi
spec:
  podSelector:
    matchExpressions: [{key: app, operator: In, values: [app1]}]
  policyTypes: [Ingress, Egress]
  ingress:
  - from:
    - namespaceSelector:
        matchExpressions: [{key: zone, operator: In, values: [dmz]}]
      podSelector:
        matchExpressions: [{key: role, operator: In, values: [client]}]
    ports: [{protocol: TCP, port: 8080}]
  egress:
  - to:
    - namespaceSelector:
        matchExpressions: [{key: zone, operator: In, values: [internal]}]
      podSelector:
        matchExpressions: [{key: role, operator: In, values: [db]}]
    ports: [{protocol: TCP, port: 3306}]
  - to:
    - namespaceSelector:
        matchExpressions: [{key: kubernetes.io/metadata.name, operator: In, values: [kube-system]}]
      podSelector:
        matchExpressions: [{key: k8s-app, operator: In, values: [kube-dns]}]
    ports: [{protocol: UDP, port: 53}, {protocol: TCP, port: 53}]
YAML
kubectl apply -f /opt/cks3-netpol/restrict-ingress-egress.yaml
