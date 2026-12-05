#!/usr/bin/env bash
# Reference solution for cks-real-3/12-falco-find-writer
export KUBECONFIG=/etc/kubernetes/admin.conf
sleep 15
journalctl -u falco --since "-10min" --no-pager | grep -i 'log files were tampered' | tail -n 3
L=$(journalctl -u falco --since "-10min" --no-pager | grep -i 'log files were tampered' | grep 'k8s_ns_name=logistics' | tail -1)
POD=$(echo "$L" | grep -o 'k8s_pod_name=[^ ]*' | cut -d= -f2)
NS=$(echo "$L" | grep -o 'k8s_ns_name=[^ ]*' | cut -d= -f2)
echo "found $NS/$POD"
mkdir -p /opt/cks-falco
printf 'namespace: %s\npod: %s\n' "$NS" "$POD" > /opt/cks-falco/log-tamper.txt
cat /opt/cks-falco/log-tamper.txt
RS=$(kubectl -n "$NS" get pod "$POD" -o jsonpath='{.metadata.ownerReferences[0].name}')
DEP=$(kubectl -n "$NS" get rs "$RS" -o jsonpath='{.metadata.ownerReferences[0].name}')
kubectl -n "$NS" scale deployment "$DEP" --replicas=0
kubectl -n "$NS" wait --for=delete pod/"$POD" --timeout=90s
