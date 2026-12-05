#!/usr/bin/env bash
# Reference solution for cks-real-3/09-sbom-cyclonedx
export KUBECONFIG=/etc/kubernetes/admin.conf
export TRIVY_CACHE_DIR=/var/lib/trivy
trivy image -q --format cyclonedx --output /opt/cks-cdx/redis.cdx.json redis:5.0.0
grep -m2 -E '"bomFormat"|"specVersion"' /opt/cks-cdx/redis.cdx.json
for f in /opt/cks-cdx/inventory/*.json; do
  img=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["metadata"]["component"]["name"] if any(c.get("name")=="libcrypto3" and c.get("version")=="3.1.4-r5" for c in d.get("components",[])) else "")' "$f")
  [[ -n "$img" ]] || continue
  echo "match: $f $img"
  for d in $(kubectl -n catalog get deploy -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[0].image}{"\n"}{end}' | awk -F= -v i="$img" '$2==i{print $1}'); do
    kubectl -n catalog scale deployment "$d" --replicas=0
  done
done
kubectl -n catalog get deploy -o wide
