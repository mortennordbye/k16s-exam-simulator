#!/usr/bin/env bash
# Reference solution for cks2/13-pki-inspect
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl x509 -in /opt/cks2-pki/server.crt -noout -text > /opt/cks2-pki/server-crt.txt
