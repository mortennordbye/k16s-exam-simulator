#!/usr/bin/env bash
# Reference solution for cks2/16-pki-verify
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl verify -CAfile /opt/cks2-pki/verify-ca.crt /opt/cks2-pki/verify.crt > /opt/cks2-pki/verify-result.txt 2>&1
