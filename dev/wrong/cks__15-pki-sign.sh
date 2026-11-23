#!/usr/bin/env bash
# Wrong answer for cks/15-pki-sign: -days 3650 instead of 365
export KUBECONFIG=/etc/kubernetes/admin.conf
cd /opt/cks-pki
openssl x509 -req -in app.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out app.crt -days 3650
