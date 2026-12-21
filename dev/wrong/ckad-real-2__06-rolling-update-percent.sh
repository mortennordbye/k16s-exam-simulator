#!/usr/bin/env bash
# Wrong answer for ckad-real-2/06-rolling-update-percent: whole numbers 2 and 1 (the same as 50% and 25%
# of 4) and "kubectl set image", which keeps the container name nginx.
# Expected: checks 1 and 2 fail (strategy strings, container name).
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n rolling patch deployment api -p \
  '{"spec":{"strategy":{"type":"RollingUpdate","rollingUpdate":{"maxSurge":2,"maxUnavailable":1}}}}'
kubectl -n rolling set image deployment/api nginx=nginx:1.27-alpine
kubectl -n rolling rollout status deployment api --timeout=180s
for _ in $(seq 60); do
  n=$(kubectl -n rolling get pods -l app=api --no-headers 2>/dev/null | wc -l)
  [[ $n -eq 4 ]] && break
  sleep 2
done
