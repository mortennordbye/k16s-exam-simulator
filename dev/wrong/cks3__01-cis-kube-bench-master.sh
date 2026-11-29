#!/usr/bin/env bash
# Wrong answer for cks3/01-cis-kube-bench-master: runs kube-bench without --targets master, so node checks are in the file
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks3-cis
kube-bench run 2>/dev/null > /opt/cks3-cis/kube-bench-master.txt
grep -c '^\[FAIL\]' /opt/cks3-cis/kube-bench-master.txt > /opt/cks3-cis/kube-bench-master-fail-count.txt
