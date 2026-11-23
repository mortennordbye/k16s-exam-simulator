#!/usr/bin/env bash
# Reference solution for cks-real-3/02-verify-binaries
cd /opt/candidate-binaries || exit 1
sha512sum -c SHA512SUMS.txt
rm -f kubelet kube-apiserver
sha512sum -c SHA512SUMS.txt
ls
