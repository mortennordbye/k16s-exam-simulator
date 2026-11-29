#!/usr/bin/env bash
# Wrong answer for cks2/18-pki-b64-dates: saves only -enddate, so the Not Before date is missing
export KUBECONFIG=/etc/kubernetes/admin.conf
base64 -d /opt/cks2-pki/embedded-ca.b64 | openssl x509 -noout -enddate > /opt/cks2-pki/embedded-ca-dates.txt
