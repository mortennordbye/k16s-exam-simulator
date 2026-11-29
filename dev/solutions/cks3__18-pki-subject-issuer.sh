#!/usr/bin/env bash
# Reference solution for cks3/18-pki-subject-issuer
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl x509 -in /opt/cks3-pki/etcd.crt -noout -subject -issuer > /opt/cks3-pki/etcd-subject-issuer.txt
cat /opt/cks3-pki/etcd-subject-issuer.txt
