#!/usr/bin/env bash
# Wrong answer for ckad-real-2/02-job-parallel: completions and parallelism swapped,
# activeDeadlineSeconds instead of ttlSecondsAfterFinished.
# Expected: checks 2, 3 and 4 fail (counts, TTL, 6 succeeded pods).
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n batch-jobs delete job checksum --ignore-not-found
cat <<'YAML' | kubectl apply -f -
apiVersion: batch/v1
kind: Job
metadata:
  name: checksum
  namespace: batch-jobs
spec:
  completions: 2
  parallelism: 6
  backoffLimit: 3
  activeDeadlineSeconds: 86400
  template:
    spec:
      restartPolicy: Never
      containers:
      - name: checksum
        image: busybox:1.37
        command: ["sh", "-c", "echo checksum ok; sleep 2"]
YAML
kubectl -n batch-jobs wait --for=condition=complete job/checksum --timeout=180s
