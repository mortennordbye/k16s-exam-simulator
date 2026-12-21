#!/usr/bin/env bash
# Wrong answer for ckad-real-2/14-requests-node-capacity: the file holds the value converted to Mi (accepted),
# the LimitRange is created first, and the container gets a memory request but no memory limit. The LimitRange
# then gives new pods the default limit 128Mi, below the request, so the ReplicaSet cannot create pods.
# Expected: 2, 4 (no memory limit; no pods run). 1, 3, 5 pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
ALLOC=$(kubectl get node node02 -o jsonpath='{.status.allocatable.memory}')
read -r MIB MEM < <(python3 -c '
import re, sys
m = re.fullmatch(r"([0-9]+)(Ki|Mi|Gi|)", sys.argv[1])
b = int(m.group(1)) * {"": 1, "Ki": 1024, "Mi": 1024**2, "Gi": 1024**3}[m.group(2)]
print(b // 1024**2, b // 10 // 1024**2)' "$ALLOC")
echo "${MIB}Mi" > /opt/course/14/node02-memory.txt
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
kubectl -n capacity set resources deployment batch-worker -c worker --requests=cpu=100m,memory="${MEM}"Mi
kubectl -n capacity scale deployment batch-worker --replicas=4
kubectl -n capacity rollout status deployment batch-worker --timeout=20s || true
kubectl -n capacity describe rs -l app=batch-worker | tail -5
