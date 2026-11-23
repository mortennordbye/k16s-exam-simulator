#!/usr/bin/env bash
# Wrong answer for cks3/16-pki-multi-org-csr: /O=dev,ops makes one organization named "dev,ops"
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl req -new -key /opt/cks3-pki/alice.key -out /opt/cks3-pki/alice.csr -subj "/CN=alice/O=dev,ops"
