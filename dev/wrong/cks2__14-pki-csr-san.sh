#!/usr/bin/env bash
# Wrong answer for cks2/14-pki-csr-san: CSR made with -subj instead of -config, so it has no SANs
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl req -new -key /opt/cks2-pki/svc.key -out /opt/cks2-pki/svc.csr -subj "/CN=svc.internal/O=platform"
