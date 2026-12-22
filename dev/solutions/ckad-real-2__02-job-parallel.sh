#!/usr/bin/env bash
# Reference solution for ckad-real-2/02-job-parallel
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n batch-jobs delete job checksum --ignore-not-found
cat <<'YAML' | kubectl apply -f -
apiVersion: batch/v1
kind: Job
metadata:
  name: checksum
  namespace: batch-jobs
spec:
  completions: 6
  parallelism: 2
  backoffLimit: 3
  ttlSecondsAfterFinished: 86400
  template:
    spec:
      restartPolicy: Never
      containers:
      - name: checksum
        image: busybox:1.37
        command: ["sh", "-c", "echo checksum ok; sleep 2"]
YAML
kubectl -n batch-jobs wait --for=condition=complete job/checksum --timeout=180s
kubectl -n batch-jobs get job checksum
