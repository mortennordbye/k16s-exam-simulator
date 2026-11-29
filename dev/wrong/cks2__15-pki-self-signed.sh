#!/usr/bin/env bash
# Wrong answer for cks2/15-pki-self-signed: -days 3650 instead of 365
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl req -new -x509 -key /opt/cks2-pki/self.key -out /opt/cks2-pki/self.crt -days 3650 -subj "/CN=self-signed"
