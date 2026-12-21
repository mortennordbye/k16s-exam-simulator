#!/usr/bin/env bash
# Wrong answer for ckad-real-1/05-rollout-undo: takes the first revision in the list (2, nginx:1.26)
# and sets maxUnavailable "0%".
# Expected: the revision file check, the image check and the strategy check fail.
export KUBECONFIG=/etc/kubernetes/admin.conf
echo 2 > /opt/course/5/revision.txt
kubectl -n delivery rollout undo deployment api --to-revision=2
kubectl -n delivery patch deployment api -p \
  '{"spec":{"strategy":{"type":"RollingUpdate","rollingUpdate":{"maxSurge":1,"maxUnavailable":"0%"}}}}'
kubectl -n delivery rollout status deployment api --timeout=120s
