#!/usr/bin/env bash
set -eo pipefail

if [[ ! -s /opt/cks2-pki/server-crt.txt ]]; then
  echo "FAIL: /opt/cks2-pki/server-crt.txt is missing or empty"
  exit 1
fi

if ! grep -qi "subject" /opt/cks2-pki/server-crt.txt; then
  echo "FAIL: server-crt.txt does not contain Subject information"
  exit 1
fi

if ! grep -q "api.example.com" /opt/cks2-pki/server-crt.txt; then
  echo "FAIL: server-crt.txt does not contain SAN entry api.example.com"
  exit 1
fi

F=/opt/cks2-pki/server-crt.txt

if ! grep -qE 'Subject:.*CN ?= ?api\.example\.com' $F 2>/dev/null; then
  echo "FAIL: server-crt.txt does not show the Subject line with CN = api.example.com"
  exit 1
fi

if ! grep -q 'X509v3 Subject Alternative Name' $F 2>/dev/null || ! grep -q 'DNS:api-internal.example.com' $F 2>/dev/null; then
  echo "FAIL: server-crt.txt does not show the full SAN block (DNS:api.example.com, DNS:api-internal.example.com)"
  exit 1
fi

# The file must hold the full text output of this certificate (openssl x509 -text).
FULL=$(python3 -c "
import sys, subprocess
ref = subprocess.run(['openssl','x509','-in','/opt/cks2-pki/server.crt','-noout','-text'], capture_output=True, text=True).stdout
have = set(l.strip() for l in open(sys.argv[1]))
need = [l.strip() for l in ref.splitlines() if l.strip()]
print('ok' if need and all(l in have for l in need) else 'missing')
" $F 2>/dev/null)
if [[ "$FULL" != "ok" ]]; then
  echo "FAIL: server-crt.txt is not the full text output of /opt/cks2-pki/server.crt (openssl x509 -noout -text)"
  exit 1
fi

echo "PASS: server-crt.txt contains Subject and SAN entries including api.example.com"
