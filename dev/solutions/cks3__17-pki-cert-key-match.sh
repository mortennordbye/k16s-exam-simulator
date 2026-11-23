#!/usr/bin/env bash
# Reference solution for cks3/17-pki-cert-key-match
export KUBECONFIG=/etc/kubernetes/admin.conf
cd /opt/cks3-pki
C=$(openssl x509 -in check.crt -noout -modulus | md5sum)
K=$(openssl rsa -in check.key -noout -modulus | md5sum)
if [[ "$C" == "$K" ]]; then echo match; else echo mismatch; fi > /opt/cks3-pki/match-result.txt
cat /opt/cks3-pki/match-result.txt
