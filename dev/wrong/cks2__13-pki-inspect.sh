#!/usr/bin/env bash
# Wrong answer for cks2/13-pki-inspect: saves only -subject and -ext subjectAltName, not the full -text output
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl x509 -in /opt/cks2-pki/server.crt -noout -subject -ext subjectAltName > /opt/cks2-pki/server-crt.txt
