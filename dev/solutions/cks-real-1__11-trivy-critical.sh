#!/usr/bin/env bash
# Reference solution for cks-real-1/11-trivy-critical
export KUBECONFIG=/etc/kubernetes/admin.conf
export TRIVY_CACHE_DIR=/var/lib/trivy
kubectl -n scan get pods -o custom-columns=NAME:.metadata.name,IMAGE:.spec.containers[0].image
for p in $(kubectl -n scan get pods -o name); do
  img=$(kubectl -n scan get "$p" -o jsonpath='{.spec.containers[0].image}')
  n=$(trivy image -q --severity CRITICAL --format json "$img" | python3 -c 'import sys,json; d=json.load(sys.stdin); print(sum(len(r.get("Vulnerabilities") or []) for r in d.get("Results",[])))')
  echo "$p $img critical=$n"
  [ "${n:-0}" -gt 0 ] && kubectl -n scan delete "$p" --now
done
kubectl -n scan get pods
