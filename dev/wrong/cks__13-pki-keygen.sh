#!/usr/bin/env bash
# Wrong answer for cks/13-pki-keygen: key size left at the default 2048 bit
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-pki
openssl genrsa -out /opt/cks-pki/user.key 2048
chmod 600 /opt/cks-pki/user.key
