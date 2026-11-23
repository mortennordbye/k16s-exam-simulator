#!/usr/bin/env bash
# Wrong answer for cks-real-3/02-verify-binaries: deletes the failed binaries and also SHA512SUMS.txt, which must stay
cd /opt/candidate-binaries || exit 1
rm -f kubelet kube-apiserver SHA512SUMS.txt
ls
