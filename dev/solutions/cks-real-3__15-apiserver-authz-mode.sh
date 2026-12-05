#!/usr/bin/env bash
# Reference solution for cks-real-3/15-apiserver-authz-mode
export KUBECONFIG=/etc/kubernetes/admin.conf
M=/etc/kubernetes/manifests/kube-apiserver.yaml

wait_api() { local old="$1"; for i in $(seq 1 180); do new=$(pgrep -xo kube-apiserver); [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1 && return 0; sleep 1; done; echo "apiserver not back"; }

cp "$M" /root/kube-apiserver.yaml.bak
OLD=$(pgrep -xo kube-apiserver)
sed -i -E 's/--authorization-mode=[^[:space:]"]*/--authorization-mode=Node,RBAC/' "$M"
grep -qE -- '--enable-admission-plugins=.*NodeRestriction' "$M" ||
  sed -i -E 's/(--enable-admission-plugins=[^[:space:]"]*)/\1,NodeRestriction/' "$M"
grep -E -- '--authorization-mode|--enable-admission-plugins' "$M"
wait_api "$OLD"
kubectl -n kube-system wait --for=condition=Ready pod -l component=kube-controller-manager --timeout=120s || true  # CrashLoop back-off after many restarts, see TESTING.md
kubectl -n kube-system wait --for=condition=Ready pod -l component=kube-scheduler --timeout=120s || true  # CrashLoop back-off after many restarts, see TESTING.md
SA=system:serviceaccount:team-analytics:report-bot
kubectl auth can-i list secrets -n team-analytics --as $SA
kubectl auth can-i list pods -n team-analytics --as $SA
kubectl --kubeconfig /etc/kubernetes/kubelet.conf label node node01 k16s-probe=x --dry-run=server
