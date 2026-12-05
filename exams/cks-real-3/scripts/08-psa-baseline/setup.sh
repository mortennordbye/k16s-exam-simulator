#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=telemetry

kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
# Remove every Pod Security label first, so the broken workload can be created again.
for m in enforce warn audit; do
  kubectl label namespace $NS "pod-security.kubernetes.io/$m-" "pod-security.kubernetes.io/$m-version-" >/dev/null 2>&1 || true
done

kubectl -n $NS delete deployment node-agent --ignore-not-found >/dev/null
kubectl -n $NS delete pod debug-shell log-shipper --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true

cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: node-agent
  namespace: telemetry
spec:
  replicas: 2
  selector:
    matchLabels: {app: node-agent}
  template:
    metadata:
      labels: {app: node-agent}
    spec:
      hostNetwork: true
      hostPID: true
      terminationGracePeriodSeconds: 3
      containers:
      - name: agent
        image: busybox:1.37
        command: ["sh", "-c", "while true; do ls /host/logs >/dev/null; sleep 30; done"]
        securityContext:
          privileged: true
        volumeMounts:
        - name: logs
          mountPath: /host/logs
          readOnly: true
      volumes:
      - name: logs
        hostPath:
          path: /var/log
          type: Directory
---
apiVersion: v1
kind: Pod
metadata:
  name: debug-shell
  namespace: telemetry
  labels: {app: debug-shell}
spec:
  terminationGracePeriodSeconds: 3
  containers:
  - name: shell
    image: busybox:1.37
    command: ["sleep", "infinity"]
    securityContext:
      privileged: true
---
apiVersion: v1
kind: Pod
metadata:
  name: log-shipper
  namespace: telemetry
  labels: {app: log-shipper}
spec:
  terminationGracePeriodSeconds: 3
  containers:
  - name: shipper
    image: busybox:1.37
    command: ["sleep", "infinity"]
YAML
echo "Environment ready: deployment node-agent and pods debug-shell, log-shipper in namespace telemetry"
