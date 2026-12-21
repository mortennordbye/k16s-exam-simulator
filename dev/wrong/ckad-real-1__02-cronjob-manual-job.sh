#!/usr/bin/env bash
# Wrong answer for ckad-real-1/02-cronjob-manual-job: schedule "30 * * * *" (once an hour) and
# the Job made with --image, not from the CronJob.
# Expected: the schedule check and the "made from the CronJob" check fail.
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'YAML' | kubectl apply -f -
apiVersion: batch/v1
kind: CronJob
metadata:
  name: report
  namespace: nightly
spec:
  schedule: "30 * * * *"
  successfulJobsHistoryLimit: 5
  failedJobsHistoryLimit: 1
  jobTemplate:
    spec:
      activeDeadlineSeconds: 40
      backoffLimit: 2
      template:
        spec:
          restartPolicy: OnFailure
          containers:
          - name: report
            image: busybox:1.37
            command: ["date"]
YAML
kubectl -n nightly delete job report-manual --ignore-not-found
kubectl -n nightly create job report-manual --image=busybox:1.37 -- date
kubectl -n nightly wait --for=condition=complete job/report-manual --timeout=90s
