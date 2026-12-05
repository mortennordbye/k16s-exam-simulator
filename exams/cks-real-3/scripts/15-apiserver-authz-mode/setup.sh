#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

M=/etc/kubernetes/manifests/kube-apiserver.yaml
K=/var/lib/k16s/tasks
START=$SECONDS
mkdir -p "$K"

# Test ServiceAccount with one narrow Role (it may list pods, nothing else).
kubectl create namespace team-analytics --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n team-analytics create serviceaccount report-bot --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n team-analytics create role pod-reader --verb=get,list,watch --resource=pods --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n team-analytics create rolebinding report-bot-pod-reader --role=pod-reader \
  --serviceaccount=team-analytics:report-bot --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n team-analytics create secret generic analytics-db --from-literal=password=k16s-demo \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null

if grep -q -- '--authorization-config' "$M"; then
  echo "kube-apiserver uses --authorization-config: this task expects --authorization-mode" >&2
  exit 1
fi

BEFORE=$(md5sum "$M" | cut -d' ' -f1)
cp "$M" "$K/kube-apiserver.yaml.work"
W="$K/kube-apiserver.yaml.work"

# Safety: a left-over --authentication-config (Mock 1 task 17, drill b16) whose file is gone
# would stop the kube-apiserver at the restart. Drop the flag only in that case.
AC=$(grep -oE -- '--authentication-config=[^[:space:]"]+' "$W" | head -1 | cut -d= -f2- || true)
if [[ -n "$AC" && ! -f "$AC" ]]; then
  sed -i '/--authentication-config=/d' "$W"
fi

# AlwaysAllow instead of Node,RBAC.
if grep -q -- '--authorization-mode=' "$W"; then
  sed -i -E 's/--authorization-mode=[^[:space:]"]*/--authorization-mode=AlwaysAllow/' "$W"
else
  sed -i -E 's/^([[:space:]]*)- kube-apiserver$/&\n\1- --authorization-mode=AlwaysAllow/' "$W"
fi
# Drop NodeRestriction from the plugin list; keep the flag with the other plugins.
sed -i -E '/--enable-admission-plugins=/{s/,NodeRestriction//; s/NodeRestriction,//; s/=NodeRestriction$/=NamespaceLifecycle/}' "$W"
# Record the other plugins the candidate must keep (graded by the last check).
grep -oE -- '--enable-admission-plugins=[^[:space:]"]*' "$W" | head -1 | cut -d= -f2- | tr ',' '\n' |
  grep -vx NodeRestriction | sed '/^$/d' | paste -sd, - > "$K/m3-15-plugins" || true

if [[ "$(md5sum "$W" | cut -d' ' -f1)" != "$BEFORE" ]]; then
  # Backup outside the manifests folder (kubelet would run a copy inside it).
  cp "$M" "$K/kube-apiserver.yaml.before-15-authz"
  OLD=$(pgrep -xo kube-apiserver || true)
  cp "$W" "$M"
  # Wait for a new kube-apiserver process that is ready (about 45 s).
  for _ in $(seq 1 90); do
    NEW=$(pgrep -xo kube-apiserver || true)
    if [[ -n "$NEW" && "$NEW" != "$OLD" ]] && kubectl get --raw=/readyz >/dev/null 2>&1; then
      break
    fi
    sleep 1
  done
  kubectl get --raw=/readyz >/dev/null 2>&1 || echo "warning: kube-apiserver did not come back in time" >&2
  # controller-manager and scheduler lose their lease and restart: give them the rest of the 110 s.
  for c in kube-controller-manager kube-scheduler; do
    LEFT=$(( 110 - (SECONDS - START) ))
    (( LEFT > 5 )) || break
    kubectl -n kube-system wait --for=condition=Ready pod -l component=$c --timeout=${LEFT}s >/dev/null 2>&1 ||
      echo "warning: $c is not ready yet" >&2
  done
fi
rm -f "$W"
echo "Environment ready: kube-apiserver runs with AlwaysAllow authorization and without NodeRestriction"
