#!/usr/bin/env bash
# Reference solution for cks/15-pki-sign
export KUBECONFIG=/etc/kubernetes/admin.conf
cd /opt/cks-pki
openssl x509 -req -in app.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out app.crt -days 365
openssl verify -CAfile ca.crt app.crt
