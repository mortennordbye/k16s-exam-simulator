#!/usr/bin/env bash
# Reference solution for ckad-real-2/14-requests-node-capacity
set -e
export KUBECONFIG=/etc/kubernetes/admin.conf
ALLOC=$(kubectl get node node02 -o jsonpath='{.status.allocatable.memory}')
echo "node02 allocatable memory: $ALLOC"
echo "$ALLOC" > /opt/course/14/node02-memory.txt
# One tenth in whole Mi, rounded down (the value is normally in Ki).
MEM=$(python3 -c '
import re, sys
m = re.fullmatch(r"([0-9]+)(Ki|Mi|Gi|)", sys.argv[1])
b = int(m.group(1)) * {"": 1, "Ki": 1024, "Mi": 1024**2, "Gi": 1024**3}[m.group(2)]
print(b // 10 // 1024**2)' "$ALLOC")
echo "request per pod: ${MEM}Mi"
kubectl -n capacity set resources deployment batch-worker -c worker \
  --requests=cpu=100m,memory="${MEM}"Mi --limits=memory="${MEM}"Mi
kubectl -n capacity scale deployment batch-worker --replicas=4
cat <<'YAML' | kubectl apply -f -
apiVersion: v1
kind: LimitRange
metadata:
  name: defaults
  namespace: capacity
spec:
  limits:
  - type: Container
    defaultRequest:
      cpu: 50m
      memory: 64Mi
    default:
      cpu: 200m
      memory: 128Mi
YAML
kubectl -n capacity rollout status deployment batch-worker --timeout=180s
kubectl -n capacity get pods -o wide
