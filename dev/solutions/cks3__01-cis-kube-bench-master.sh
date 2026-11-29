#!/usr/bin/env bash
# Reference solution for cks3/01-cis-kube-bench-master
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks3-cis
kube-bench run --targets master 2>/dev/null > /opt/cks3-cis/kube-bench-master.txt
grep -c '^\[FAIL\]' /opt/cks3-cis/kube-bench-master.txt > /opt/cks3-cis/kube-bench-master-fail-count.txt
cat /opt/cks3-cis/kube-bench-master-fail-count.txt
