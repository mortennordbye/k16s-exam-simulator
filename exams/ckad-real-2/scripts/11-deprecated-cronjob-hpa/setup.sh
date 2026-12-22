#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=archive
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including ReplicaSets, Jobs and pods.
kubectl -n $NS delete cronjob,hpa,deployment --all --ignore-not-found >/dev/null
kubectl -n $NS delete rs,jobs,pods --all --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true

rm -rf /opt/course/11
mkdir -p /opt/course/11
cat > /opt/course/11/archive.yaml <<'YAML'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: archiver
  namespace: archive
  labels:
    app: archiver
spec:
  replicas: 1
  selector:
    matchLabels:
      app: archiver
  template:
    metadata:
      labels:
        app: archiver
    spec:
      terminationGracePeriodSeconds: 5
      containers:
      - name: archiver
        image: busybox:1.37
        command: ["sh", "-c", "echo archiver running; sleep infinity"]
        resources:
          requests:
            cpu: 50m
            memory: 32Mi
          limits:
            cpu: 200m
            memory: 64Mi
---
apiVersion: batch/v1beta1
kind: CronJob
metadata:
  name: archive-rotate
  namespace: archive
spec:
  schedule: "0 3 * * *"
  concurrencyPolicy: Forbid
  successfulJobsHistoryLimit: 2
  failedJobsHistoryLimit: 1
  jobTemplate:
    spec:
      backoffLimit: 2
      template:
        spec:
          restartPolicy: OnFailure
          containers:
          - name: rotate
            image: busybox:1.37
            command: ["sh", "-c", "echo rotating archives; sleep 5"]
---
apiVersion: autoscaling/v2beta2
kind: HorizontalPodAutoscaler
metadata:
  name: archiver
  namespace: archive
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: archiver
  minReplicas: 1
  maxReplicas: 4
  metrics:
  - type: Resource
    resource:
      name: cpu
      target:
        type: Utilization
        averageUtilization: 70
YAML
chown -R candidate:candidate /opt/course/11
# The Deployment already runs: it uses a served API version.
python3 -c '
import sys, yaml
d = [d for d in yaml.safe_load_all(open(sys.argv[1])) if d and d["kind"] == "Deployment"][0]
yaml.safe_dump(d, sys.stdout)
' /opt/course/11/archive.yaml | kubectl apply -f - >/dev/null
echo "Environment ready: /opt/course/11/archive.yaml, deployment archiver runs in namespace archive"
