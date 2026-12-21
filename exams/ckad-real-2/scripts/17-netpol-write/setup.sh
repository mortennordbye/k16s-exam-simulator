#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
for ns in vault partners outsiders; do
  kubectl create namespace $ns --dry-run=client -o yaml | kubectl apply -f -
  # Remove an earlier attempt: all NetworkPolicies of the three namespaces.
  kubectl -n $ns delete networkpolicy --all --ignore-not-found >/dev/null
done
kubectl -n vault delete deployment api --ignore-not-found >/dev/null
kubectl -n vault delete service api --ignore-not-found >/dev/null
kubectl -n vault delete rs,pods -l app=api --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n vault delete pod worker --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n partners delete pod client --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n outsiders delete pod intruder --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
cat <<'YAML' | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny
  namespace: vault
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api
  namespace: vault
spec:
  replicas: 1
  selector:
    matchLabels: {app: api}
  template:
    metadata:
      labels: {app: api}
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: api
  namespace: vault
spec:
  selector: {app: api}
  ports:
  - port: 80
    targetPort: 80
---
apiVersion: v1
kind: Pod
metadata:
  name: worker
  namespace: vault
  labels: {app: worker}
spec:
  terminationGracePeriodSeconds: 1
  containers:
  - name: worker
    image: busybox:1.37
    command: ["sleep", "infinity"]
---
apiVersion: v1
kind: Pod
metadata:
  name: client
  namespace: partners
  labels: {app: client}
spec:
  terminationGracePeriodSeconds: 1
  containers:
  - name: client
    image: busybox:1.37
    command: ["sleep", "infinity"]
---
apiVersion: v1
kind: Pod
metadata:
  name: intruder
  namespace: outsiders
  labels: {app: intruder}
spec:
  containers:
  - name: intruder
    image: nginx:1.27-alpine
    ports:
    - containerPort: 80
YAML
# Saved for the guard check: default-deny must not change.
mkdir -p /var/lib/k16s-ckad
kubectl -n vault get networkpolicy default-deny -o json | python3 -c '
import sys, json, hashlib
print(hashlib.sha256(json.dumps(json.load(sys.stdin)["spec"], sort_keys=True).encode()).hexdigest())' \
  > /var/lib/k16s-ckad/m2-17-default-deny.sha256
echo "Environment ready: api and worker with default-deny in vault, client in partners, intruder in outsiders"
