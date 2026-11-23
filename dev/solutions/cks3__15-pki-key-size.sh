#!/usr/bin/env bash
# Reference solution for cks3/15-pki-key-size
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks3-pki
openssl genrsa -out /opt/cks3-pki/user.key 3072
chmod 600 /opt/cks3-pki/user.key
openssl rsa -in /opt/cks3-pki/user.key -text -noout | grep 'Private-Key'
