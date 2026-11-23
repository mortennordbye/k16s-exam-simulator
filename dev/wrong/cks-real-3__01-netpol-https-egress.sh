#!/usr/bin/env bash
# Wrong answer for cks-real-3/01-netpol-https-egress: puts the ipBlock and the kube-system peer in one rule with all ports (443 also to kube-system, 53 to the internet)
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl apply -f - <<'Y'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: deny-all-egress, namespace: netpol-external}
spec:
  podSelector: {}
  policyTypes: [Egress]
Y
mkdir -p /opt/cks3-netpol
cat > /opt/cks3-netpol/allow-external-https.yaml <<'Y'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: allow-external-https, namespace: netpol-external}
spec:
  podSelector: {matchLabels: {app: client}}
  policyTypes: [Egress]
  egress:
  - to:
    - ipBlock: {cidr: 0.0.0.0/0, except: [169.254.169.254/32, 10.10.0.0/16]}
    - namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: kube-system}}
    ports: [{protocol: TCP, port: 443}, {protocol: UDP, port: 53}, {protocol: TCP, port: 53}]
Y
kubectl apply -f /opt/cks3-netpol/allow-external-https.yaml
