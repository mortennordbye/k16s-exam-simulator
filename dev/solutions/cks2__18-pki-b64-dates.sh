#!/usr/bin/env bash
# Reference solution for cks2/18-pki-b64-dates
export KUBECONFIG=/etc/kubernetes/admin.conf
base64 -d /opt/cks2-pki/embedded-ca.b64 | openssl x509 -noout -dates > /opt/cks2-pki/embedded-ca-dates.txt
