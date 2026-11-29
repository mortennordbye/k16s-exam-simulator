#!/usr/bin/env bash
set -eo pipefail

if [[ ! -f /opt/cks3-pki/alice.csr ]]; then
  echo "FAIL: /opt/cks3-pki/alice.csr not found"
  exit 1
fi

SUBJECT=$(openssl req -in /opt/cks3-pki/alice.csr -noout -subject 2>/dev/null)
if ! echo "$SUBJECT" | grep -q 'CN\s*=\s*alice\|CN = alice'; then
  echo "FAIL: CSR subject does not contain CN=alice (got: $SUBJECT)"
  exit 1
fi

if ! echo "$SUBJECT" | grep -q 'O\s*=\s*dev\|O = dev'; then
  echo "FAIL: CSR subject does not contain O=dev (got: $SUBJECT)"
  exit 1
fi

if ! echo "$SUBJECT" | grep -q 'O\s*=\s*ops\|O = ops'; then
  echo "FAIL: CSR subject does not contain O=ops (got: $SUBJECT)"
  exit 1
fi

if ! openssl req -in /opt/cks3-pki/alice.csr -noout -verify 2>/dev/null; then
  echo "FAIL: CSR signature verification failed"
  exit 1
fi

# Exact subject values: CN is alice and the O values are exactly dev and ops
# (not "alice2", not one O named "dev,ops", no extra group).
R=$(openssl req -in /opt/cks3-pki/alice.csr -noout -subject -nameopt RFC2253 2>/dev/null | python3 -c "
import sys, re
s = sys.stdin.read().strip()
s = s.split('=', 1)[1] if s.lower().startswith('subject=') else s
cn, o = [], []
for part in re.split(r'(?<!\\\\),', s):
    k, _, v = part.partition('=')
    if k == 'CN': cn.append(v)
    if k == 'O': o.append(v)
print('ok' if cn == ['alice'] and sorted(o) == ['dev', 'ops'] else 'bad')
" 2>/dev/null)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: CSR subject must have exactly CN=alice and the two organizations O=dev and O=ops"
  exit 1
fi

CSR_PUB=$(openssl req -in /opt/cks3-pki/alice.csr -noout -pubkey 2>/dev/null)
KEY_PUB=$(openssl pkey -in /opt/cks3-pki/alice.key -pubout 2>/dev/null)
if [[ -z "$CSR_PUB" || "$CSR_PUB" != "$KEY_PUB" ]]; then
  echo "FAIL: alice.csr is not made with the existing key /opt/cks3-pki/alice.key"
  exit 1
fi

echo "PASS: alice.csr has CN=alice with organizations dev and ops"
