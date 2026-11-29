#!/usr/bin/env bash
# Wrong answer for cks-real-1/03-verify-binaries: deletes kubelet but keeps kube-apiserver, which also fails the checksum
cd /opt/candidate-binaries || exit 1
rm -f kubelet
ls /opt/candidate-binaries
