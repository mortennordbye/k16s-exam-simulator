#!/usr/bin/env bash
# Wrong answer for cks3/15-pki-key-size: no key size argument, so openssl makes a 2048-bit key
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks3-pki
openssl genrsa -out /opt/cks3-pki/user.key
chmod 600 /opt/cks3-pki/user.key
