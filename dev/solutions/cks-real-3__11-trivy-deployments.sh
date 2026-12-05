#!/usr/bin/env bash
# Reference solution for cks-real-3/11-trivy-deployments
export KUBECONFIG=/etc/kubernetes/admin.conf
export TRIVY_CACHE_DIR=/var/lib/trivy
NS=marketplace
mkdir -p /opt/cks-trivy
: > /tmp/k16s-crit.txt
for d in $(kubectl -n $NS get deploy -o jsonpath='{.items[*].metadata.name}'); do
  for img in $(kubectl -n $NS get deploy "$d" -o jsonpath='{.spec.template.spec.containers[*].image}'); do
    n=$(trivy image -q --severity CRITICAL --format json "$img" | python3 -c 'import sys,json; d=json.load(sys.stdin); print(sum(len(r.get("Vulnerabilities") or []) for r in d.get("Results",[])))')
    echo "$d $img critical=$n"
    if [ "${n:-0}" -gt 0 ]; then echo "$d" >> /tmp/k16s-crit.txt; fi
  done
done
sort -u /tmp/k16s-crit.txt > /opt/cks-trivy/critical-deployments.txt
for d in $(cat /opt/cks-trivy/critical-deployments.txt); do kubectl -n $NS scale deployment "$d" --replicas=0; done
cat /opt/cks-trivy/critical-deployments.txt
kubectl -n $NS get deploy
