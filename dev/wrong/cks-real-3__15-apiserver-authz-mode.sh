#!/usr/bin/env bash
# Wrong answer for cks-real-3/15-apiserver-authz-mode: fixes the authorization mode,
# but does not enable NodeRestriction (the kubelet can still change other nodes)
export KUBECONFIG=/etc/kubernetes/admin.conf
M=/etc/kubernetes/manifests/kube-apiserver.yaml

wait_api() { local old="$1"; for i in $(seq 1 180); do new=$(pgrep -xo kube-apiserver); [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1 && return 0; sleep 1; done; echo "apiserver not back"; }

cp "$M" /root/kube-apiserver.yaml.bak
OLD=$(pgrep -xo kube-apiserver)
sed -i -E 's/--authorization-mode=[^[:space:]"]*/--authorization-mode=Node,RBAC/' "$M"
wait_api "$OLD"
kubectl -n kube-system wait --for=condition=Ready pod -l component=kube-controller-manager --timeout=120s || true  # CrashLoop back-off after many restarts, see TESTING.md
kubectl auth can-i list secrets -n team-analytics --as system:serviceaccount:team-analytics:report-bot
