#!/usr/bin/env bash
# Reference solution for cks2/17-pki-ca-cert
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl req -new -x509 -key /opt/cks2-pki/ca2.key -out /opt/cks2-pki/ca2.crt -days 730 -subj "/CN=cluster-ca"
openssl x509 -in /opt/cks2-pki/ca2.crt -noout -text | grep -q "CA:TRUE" || openssl req -new -x509 -key /opt/cks2-pki/ca2.key -out /opt/cks2-pki/ca2.crt -days 730 -subj "/CN=cluster-ca" -addext "basicConstraints=critical,CA:TRUE"
