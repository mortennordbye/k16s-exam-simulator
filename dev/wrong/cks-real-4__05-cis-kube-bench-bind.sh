#!/usr/bin/env bash
# Wrong answer for cks-real-4/05-cis-kube-bench-bind: output saved, controller-manager fixed,
# scheduler (1.4.2) forgotten
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/course/kube-bench
kube-bench run --targets master > /opt/course/kube-bench/master.txt 2>/dev/null
sed -i -e 's/--bind-address=0.0.0.0/--bind-address=127.0.0.1/' \
  -e 's/^\(\s*\)- --bind-address=127.0.0.1/&\n\1- --use-service-account-credentials=true/' /etc/kubernetes/manifests/kube-controller-manager.yaml
for _ in $(seq 1 90); do
  a=$(ps -ewwo args | grep -E '^kube-controller-manager ' | head -1)
  [[ "$a" == *"--use-service-account-credentials=true"* ]] && break; sleep 1
done
kubectl -n kube-system wait --for=condition=Ready pod/kube-controller-manager-controlplane --timeout=90s
