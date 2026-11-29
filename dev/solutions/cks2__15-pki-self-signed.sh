#!/usr/bin/env bash
# Reference solution for cks2/15-pki-self-signed
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl req -new -x509 -key /opt/cks2-pki/self.key -out /opt/cks2-pki/self.crt -days 365 -subj "/CN=self-signed"
