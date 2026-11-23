#!/usr/bin/env bash
# Wrong answer for cks3/18-pki-subject-issuer: second command uses > instead of >>, so only the Issuer line is left
export KUBECONFIG=/etc/kubernetes/admin.conf
openssl x509 -in /opt/cks3-pki/etcd.crt -noout -subject > /opt/cks3-pki/etcd-subject-issuer.txt
openssl x509 -in /opt/cks3-pki/etcd.crt -noout -issuer > /opt/cks3-pki/etcd-subject-issuer.txt
