#!/usr/bin/env bash
set -eo pipefail

if [[ ! -f /opt/cks2-pki/svc.csr ]]; then
  echo "FAIL: /opt/cks2-pki/svc.csr not found"
  exit 1
fi

if ! openssl req -in /opt/cks2-pki/svc.csr -noout 2>/dev/null; then
  echo "FAIL: /opt/cks2-pki/svc.csr is not a valid CSR"
  exit 1
fi

CSR_TEXT=$(openssl req -in /opt/cks2-pki/svc.csr -noout -text 2>/dev/null)

if ! echo "$CSR_TEXT" | grep -q "svc.internal"; then
  echo "FAIL: CSR does not contain SAN DNS:svc.internal"
  exit 1
fi

if ! echo "$CSR_TEXT" | grep -q "svc.cluster.local"; then
  echo "FAIL: CSR does not contain SAN DNS:svc.cluster.local"
  exit 1
fi

SAN=$(echo "$CSR_TEXT" | grep -A1 'X509v3 Subject Alternative Name' | tail -1)
if ! grep -q 'DNS:svc.internal' <<< "$SAN" || ! grep -q 'DNS:svc.cluster.local' <<< "$SAN"; then
  echo "FAIL: CSR has no Subject Alternative Name extension with DNS:svc.internal and DNS:svc.cluster.local"
  exit 1
fi

if ! grep -q 'IP Address:10.96.0.1' <<< "$SAN"; then
  echo "FAIL: CSR does not contain SAN IP Address:10.96.0.1"
  exit 1
fi

if ! grep -qE 'Subject:.*CN ?= ?svc\.internal' <<< "$CSR_TEXT"; then
  echo "FAIL: CSR subject is not CN = svc.internal (from svc-csr.conf)"
  exit 1
fi

CSR_PUB=$(openssl req -in /opt/cks2-pki/svc.csr -noout -pubkey 2>/dev/null)
KEY_PUB=$(openssl pkey -in /opt/cks2-pki/svc.key -pubout 2>/dev/null)
if [[ -z "$CSR_PUB" || "$CSR_PUB" != "$KEY_PUB" ]]; then
  echo "FAIL: CSR was not created with the key /opt/cks2-pki/svc.key"
  exit 1
fi

if ! openssl req -in /opt/cks2-pki/svc.csr -noout -verify >/dev/null 2>&1; then
  echo "FAIL: CSR signature does not verify"
  exit 1
fi

echo "PASS: svc.csr contains SANs svc.internal and svc.cluster.local"
