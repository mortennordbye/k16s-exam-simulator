#!/usr/bin/env bash
# Wrong answer for cks2/17-pki-ca-cert: -days 730 left out, so the certificate is valid for the default 30 days
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl req -new -x509 -key /opt/cks2-pki/ca2.key -out /opt/cks2-pki/ca2.crt -subj "/CN=cluster-ca"
