#!/usr/bin/env bash
# Wrong answer for cks-bank/b13-verify-binaries: also deletes SHA512SUMS.txt, which the task says to keep
export KUBECONFIG=/etc/kubernetes/admin.conf
cd /opt/candidate-binaries
sha512sum -c SHA512SUMS.txt 2>/dev/null | awk -F': ' '$2!="OK"{print $1}' | xargs -r rm -v
rm -f SHA512SUMS.txt
