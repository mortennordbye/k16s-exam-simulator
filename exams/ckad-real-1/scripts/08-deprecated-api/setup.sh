#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=legacy
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including ReplicaSets, Jobs and pods.
kubectl -n $NS delete deployment,service,ingress,cronjob,pdb --all --ignore-not-found >/dev/null
kubectl -n $NS delete rs,jobs,pods --all --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true

mkdir -p /opt/course/8
cat > /opt/course/8/legacy.yaml <<'YAML'
apiVersion: v1
kind: Service
metadata:
  name: legacy-web
  namespace: legacy
spec:
  selector:
    app: legacy-web
  ports:
  - port: 80
    targetPort: 80
---
apiVersion: apps/v1beta1
kind: Deployment
metadata:
  name: legacy-web
  namespace: legacy
spec:
  replicas: 2
  template:
    metadata:
      labels:
        app: legacy-web
    spec:
      containers:
      - name: web
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
---
apiVersion: extensions/v1beta1
kind: Ingress
metadata:
  name: legacy-web
  namespace: legacy
  annotations:
    kubernetes.io/ingress.class: traefik
spec:
  rules:
  - http:
      paths:
      - path: /legacy
        backend:
          serviceName: legacy-web
          servicePort: 80
---
apiVersion: batch/v1beta1
kind: CronJob
metadata:
  name: legacy-cleanup
  namespace: legacy
spec:
  schedule: "*/30 * * * *"
  jobTemplate:
    spec:
      template:
        spec:
          restartPolicy: OnFailure
          containers:
          - name: cleanup
            image: busybox:1.37
            command: ["sh", "-c", "echo cleanup done"]
---
apiVersion: policy/v1beta1
kind: PodDisruptionBudget
metadata:
  name: legacy-web
  namespace: legacy
spec:
  minAvailable: 1
  selector:
    matchLabels:
      app: legacy-web
YAML
chown -R candidate:candidate /opt/course/8
echo "Environment ready: /opt/course/8/legacy.yaml (not applied), namespace legacy"
