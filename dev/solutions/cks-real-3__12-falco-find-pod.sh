#!/usr/bin/env bash
# Reference solution for cks-real-3/12-falco-find-pod
export KUBECONFIG=/etc/kubernetes/admin.conf
sleep 10
journalctl -u falco --since "-10min" --no-pager | grep shadow | tail -n 3
L=$(journalctl -u falco --since "-10min" --no-pager | grep '/etc/shadow' | grep -o 'k8s_pod_name=[^ ]* k8s_ns_name=[^ ]*' | tail -1)
POD=$(echo "$L" | sed 's/k8s_pod_name=\([^ ]*\) .*/\1/'); NS=$(echo "$L" | sed 's/.*k8s_ns_name=//')
echo "found $NS/$POD"
mkdir -p /opt/cks-falco
echo "$NS/$POD" > /opt/cks-falco/suspicious-pod.txt
RS=$(kubectl -n "$NS" get pod "$POD" -o jsonpath='{.metadata.ownerReferences[0].name}')
DEP=$(kubectl -n "$NS" get rs "$RS" -o jsonpath='{.metadata.ownerReferences[0].name}')
kubectl -n "$NS" scale deployment "$DEP" --replicas=0
kubectl -n "$NS" wait --for=delete pod/"$POD" --timeout=90s
