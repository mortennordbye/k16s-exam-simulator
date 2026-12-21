#!/usr/bin/env bash
# Reference solution for ckad-real-1/05-rollout-undo
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n delivery rollout history deployment api
# Find the revision with nginx:1.27-alpine from the history, like the candidate does.
rev=""
for r in $(kubectl -n delivery rollout history deployment api | awk 'NR>2 && $1 ~ /^[0-9]+$/ {print $1}'); do
  out=$(kubectl -n delivery rollout history deployment api --revision="$r")
  if grep -qE 'Image:[[:space:]]+nginx:1\.27-alpine[[:space:]]*$' <<< "$out"; then
    rev=$r
  fi
done
echo "revision with nginx:1.27-alpine: $rev"
[[ -n "$rev" ]]
echo "$rev" > /opt/course/5/revision.txt
kubectl -n delivery rollout undo deployment api --to-revision="$rev"
kubectl -n delivery patch deployment api -p \
  '{"spec":{"strategy":{"type":"RollingUpdate","rollingUpdate":{"maxSurge":1,"maxUnavailable":0}}}}'
kubectl -n delivery rollout status deployment api --timeout=120s
# Wait until the pods of the broken revision are gone.
for _ in $(seq 60); do
  n=$(kubectl -n delivery get pods -l app=api --no-headers 2>/dev/null | wc -l)
  [[ $n -eq 3 ]] && break
  sleep 2
done
kubectl -n delivery get pods -l app=api
