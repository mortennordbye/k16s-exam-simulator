#!/usr/bin/env bash
# Wrong answer for cks2/16-pki-verify: -CAfile left out, so verify fails with unable to get local issuer certificate
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl verify /opt/cks2-pki/verify.crt > /opt/cks2-pki/verify-result.txt 2>&1 || true
