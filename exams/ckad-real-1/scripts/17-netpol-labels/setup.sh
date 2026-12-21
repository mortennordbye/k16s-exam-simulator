#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=netpol-tiers
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
# Remove an earlier attempt: pods (labels), services and all NetworkPolicies.
kubectl -n $NS delete pod frontend backend db --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n $NS delete networkpolicy --all --ignore-not-found >/dev/null
kubectl -n $NS delete service --all --ignore-not-found >/dev/null
for p in frontend backend db; do
  kubectl -n $NS run $p --image=nginx:1.27-alpine --labels=app=$p --port=80
  kubectl -n $NS expose pod $p --port=80 >/dev/null
done
cat <<'YAML' | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny-ingress
  namespace: netpol-tiers
spec:
  podSelector: {}
  policyTypes: [Ingress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: backend-ingress
  namespace: netpol-tiers
spec:
  podSelector:
    matchLabels: {role: backend}
  policyTypes: [Ingress]
  ingress:
  - from:
    - podSelector:
        matchLabels: {tier: web}
    ports:
    - protocol: TCP
      port: 80
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: db-ingress
  namespace: netpol-tiers
spec:
  podSelector:
    matchLabels: {role: db}
  policyTypes: [Ingress]
  ingress:
  - from:
    - podSelector:
        matchLabels: {tier: api}
    ports:
    - protocol: TCP
      port: 80
YAML
# Saved for the guard check: the NetworkPolicies must not change, and no new one may be added.
mkdir -p /var/lib/k16s-ckad
kubectl -n $NS get networkpolicies -o json | python3 -c '
import sys, json, hashlib
items = sorted((p["metadata"]["name"], p["spec"]) for p in json.load(sys.stdin)["items"])
print(hashlib.sha256(json.dumps(items, sort_keys=True).encode()).hexdigest())' \
  > /var/lib/k16s-ckad/17-netpol.sha256
echo "Environment ready: pods frontend, backend, db and three NetworkPolicies in namespace netpol-tiers"
