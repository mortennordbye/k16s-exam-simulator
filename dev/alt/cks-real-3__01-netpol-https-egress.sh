#!/usr/bin/env bash
# Alternative valid answer for cks-real-3/01-netpol-https-egress: the pod
# selector and the kube-system namespace selector use matchExpressions.
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl apply -f - <<'YAML'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: deny-all-egress, namespace: netpol-external}
spec:
  podSelector: {}
  policyTypes: [Egress]
YAML
mkdir -p /opt/cks3-netpol
cat > /opt/cks3-netpol/allow-external-https.yaml <<'YAML'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: allow-external-https, namespace: netpol-external}
spec:
  podSelector:
    matchExpressions: [{key: app, operator: In, values: [client]}]
  policyTypes: [Egress]
  egress:
  - to:
    - ipBlock: {cidr: 0.0.0.0/0, except: [169.254.169.254/32, 10.10.0.0/16]}
    ports: [{protocol: TCP, port: 443}]
  - to:
    - namespaceSelector:
        matchExpressions: [{key: kubernetes.io/metadata.name, operator: In, values: [kube-system]}]
    ports: [{protocol: UDP, port: 53}, {protocol: TCP, port: 53}]
YAML
kubectl apply -f /opt/cks3-netpol/allow-external-https.yaml
