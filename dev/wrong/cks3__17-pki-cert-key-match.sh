#!/usr/bin/env bash
# Wrong answer for cks3/17-pki-cert-key-match: compares the certificate with real.key instead of check.key, so it writes match
export KUBECONFIG=/etc/kubernetes/admin.conf
cd /opt/cks3-pki
C=$(openssl x509 -in check.crt -noout -modulus | md5sum)
K=$(openssl rsa -in real.key -noout -modulus | md5sum)
if [[ "$C" == "$K" ]]; then echo match; else echo mismatch; fi > /opt/cks3-pki/match-result.txt
