#!/usr/bin/env bash
# Wrong answer for cks3/02-cis-kube-bench-node: greps FAIL without the ^\[FAIL\] anchor, so the summary line "N checks FAIL" adds the word "checks"
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks3-cis
kube-bench run --targets node 2>/dev/null > /opt/cks3-cis/kube-bench-node.txt
grep 'FAIL' /opt/cks3-cis/kube-bench-node.txt | awk '{print $2}' > /opt/cks3-cis/kube-bench-node-fails.txt
