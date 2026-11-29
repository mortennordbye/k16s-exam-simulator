#!/usr/bin/env bash
# Reference solution for cks/14-pki-csr
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl req -new -key /opt/cks-pki/alice.key -out /opt/cks-pki/alice.csr -subj "/CN=alice/O=dev/O=ops"
openssl req -in /opt/cks-pki/alice.csr -noout -subject
