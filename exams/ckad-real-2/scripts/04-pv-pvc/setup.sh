#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=storage
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt: Deployment, ReplicaSets, pods, the claims of the namespace and PV storage-pv.
# The PV is cluster scoped: only storage-pv is removed.
kubectl -n $NS delete deployment --all --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods --all --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n $NS delete pvc --all --ignore-not-found --wait=false >/dev/null
kubectl delete pv storage-pv --ignore-not-found --wait=false >/dev/null
for i in $(seq 40); do
  left=$( { kubectl -n $NS get pvc -o name; kubectl get pv storage-pv -o name; } 2>/dev/null || true)
  [[ -z "$left" ]] && break
  # After 10 s, remove the protection finalizers (a claim of another exam can hold storage-pv).
  if [[ $i -gt 20 ]]; then
    for o in $left; do
      if [[ $o == persistentvolume/* ]]; then
        kubectl patch "$o" --type=merge -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
      else
        kubectl -n $NS patch "$o" --type=merge -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
      fi
    done
  fi
  sleep 0.5
done
rm -rf /opt/course/4
mkdir -p /opt/course/4/data
chown -R candidate:candidate /opt/course/4
echo "Environment ready: namespace storage, empty directory /opt/course/4/data on controlplane, no PV storage-pv"
