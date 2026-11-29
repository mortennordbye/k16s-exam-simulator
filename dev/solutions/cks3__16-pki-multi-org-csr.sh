#!/usr/bin/env bash
# Reference solution for cks3/16-pki-multi-org-csr
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl req -new -key /opt/cks3-pki/alice.key -out /opt/cks3-pki/alice.csr -subj "/CN=alice/O=dev/O=ops"
openssl req -in /opt/cks3-pki/alice.csr -noout -subject
