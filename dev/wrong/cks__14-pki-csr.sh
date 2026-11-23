#!/usr/bin/env bash
# Wrong answer for cks/14-pki-csr: both groups in one O field (O=dev,ops) instead of two O entries
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl req -new -key /opt/cks-pki/alice.key -out /opt/cks-pki/alice.csr -subj "/CN=alice/O=dev,ops"
