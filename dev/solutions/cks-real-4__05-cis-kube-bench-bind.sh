#!/usr/bin/env bash
# Reference solution for cks-real-4/05-cis-kube-bench-bind
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/course/kube-bench
kube-bench run --targets master > /opt/course/kube-bench/master.txt 2>/dev/null
sed -i 's/--bind-address=0.0.0.0/--bind-address=127.0.0.1/' /etc/kubernetes/manifests/kube-scheduler.yaml
sed -i -e 's/--bind-address=0.0.0.0/--bind-address=127.0.0.1/' \
  -e 's/^\(\s*\)- --bind-address=127.0.0.1/&\n\1- --use-service-account-credentials=true/' /etc/kubernetes/manifests/kube-controller-manager.yaml
for _ in $(seq 1 90); do
  a=$(ps -ewwo args | grep -E '^kube-controller-manager ' | head -1); b=$(ps -ewwo args | grep -E '^kube-scheduler ' | head -1)
  [[ "$a" == *"--use-service-account-credentials=true"* && "$b" == *"--bind-address=127.0.0.1"* ]] && break; sleep 1
done
kubectl -n kube-system wait --for=condition=Ready pod/kube-controller-manager-controlplane pod/kube-scheduler-controlplane --timeout=90s
