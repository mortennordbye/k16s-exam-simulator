#!/usr/bin/env bash
# Reference solution for cks/13-pki-keygen
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-pki
openssl genrsa -out /opt/cks-pki/user.key 3072
chmod 600 /opt/cks-pki/user.key
openssl pkey -in /opt/cks-pki/user.key -text -noout | head -1
