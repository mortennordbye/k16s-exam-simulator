#!/usr/bin/env bash
# Wrong answer for ckad-real-2/10-top-and-logs: the busy pod is found, but the logs are saved with
# --all-containers, so the file also holds the lines of container app.
# Expected: check 3 (only audit lines) fails; 1 and 2 pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
for _ in $(seq 1 30); do
  TOP=$(kubectl top pod -n telemetry --sort-by=cpu --no-headers 2>/dev/null | awk 'NR==1 {print $1}')
  N=$(kubectl top pod -n telemetry --no-headers 2>/dev/null | wc -l)
  [[ -n "$TOP" && "$N" -ge 4 ]] && break
  sleep 10
done
echo "$TOP" > /opt/course/10/top-pod.txt
kubectl -n telemetry logs multi --all-containers > /opt/course/10/audit.log
