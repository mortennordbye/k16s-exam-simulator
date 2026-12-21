#!/usr/bin/env bash
# Reference solution for ckad-real-2/10-top-and-logs
export KUBECONFIG=/etc/kubernetes/admin.conf
# The metrics server needs about a minute after pod start before it reports the pods.
for _ in $(seq 1 30); do
  TOP=$(kubectl top pod -n telemetry --sort-by=cpu --no-headers 2>/dev/null | awk 'NR==1 {print $1}')
  N=$(kubectl top pod -n telemetry --no-headers 2>/dev/null | wc -l)
  [[ -n "$TOP" && "$N" -ge 4 ]] && break
  sleep 10
done
echo "$TOP" > /opt/course/10/top-pod.txt
kubectl -n telemetry logs multi -c audit > /opt/course/10/audit.log
chown candidate:candidate /opt/course/10/top-pod.txt /opt/course/10/audit.log
cat /opt/course/10/top-pod.txt
