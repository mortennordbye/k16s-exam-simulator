#!/usr/bin/env bash
# Reference solution for cks2/14-pki-csr-san
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl req -new -key /opt/cks2-pki/svc.key -out /opt/cks2-pki/svc.csr -config /opt/cks2-pki/svc-csr.conf
