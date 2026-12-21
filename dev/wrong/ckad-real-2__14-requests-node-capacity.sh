#!/usr/bin/env bash
# Wrong answer for ckad-real-2/14-requests-node-capacity: reads the Capacity line of "kubectl describe node"
# instead of Allocatable. The file holds the capacity, and the request is one tenth of the capacity. The kubelet
# keeps memory for eviction (default 100Mi), so capacity is more than allocatable and one tenth of it is too much.
# The 4 pods still fit on node02.
# Expected: 1, 2 (capacity, not allocatable). 3, 4 pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
CAP=$(kubectl get node node02 -o jsonpath='{.status.capacity.memory}')
echo "node02 capacity memory: $CAP (allocatable: $(kubectl get node node02 -o jsonpath='{.status.allocatable.memory}'))"
echo "$CAP" > /opt/course/14/node02-memory.txt
MEM=$(python3 -c '
import re, sys
m = re.fullmatch(r"([0-9]+)(Ki|Mi|Gi|)", sys.argv[1])
b = int(m.group(1)) * {"": 1, "Ki": 1024, "Mi": 1024**2, "Gi": 1024**3}[m.group(2)]
print(b // 10 // 1024**2)' "$CAP")
kubectl -n capacity set resources deployment batch-worker -c worker --requests=cpu=100m,memory="${MEM}"Mi
kubectl -n capacity scale deployment batch-worker --replicas=4
kubectl -n capacity rollout status deployment batch-worker --timeout=120s || true
