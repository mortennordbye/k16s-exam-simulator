#!/usr/bin/env bash
set -eo pipefail

CSR="/opt/cks-pki/alice.csr"

if [[ ! -f "$CSR" ]]; then
  echo "FAIL: CSR not found at $CSR"
  exit 1
fi

# Verify it's a valid CSR
if ! openssl req -in "$CSR" -noout 2>/dev/null; then
  echo "FAIL: $CSR is not a valid PEM-encoded CSR"
  exit 1
fi

SUBJECT=$(openssl req -in "$CSR" -noout -subject 2>/dev/null)

# subj_has ATTR VALUE: the subject has ATTR with exactly VALUE (not "devops" for "dev")
subj_has() {
  openssl req -in "$CSR" -noout -subject -nameopt RFC2253 2>/dev/null | python3 -c "
import sys,re
s=sys.stdin.read().strip()
s=s[len('subject='):] if s.startswith('subject=') else s
parts=[p.strip() for p in re.split(r'(?<!\\\\)[,+]', s)]
vals=[p.split('=',1)[1] for p in parts if '=' in p and p.split('=',1)[0].strip()==sys.argv[1]]
assert sys.argv[2] in vals and (sys.argv[1]!='CN' or vals==[sys.argv[2]])
print('ok')
" "$1" "$2" 2>/dev/null | grep -q ok
}

# CN=alice
if ! subj_has CN alice; then
  echo "FAIL: CSR subject missing CN=alice (got: $SUBJECT)"
  exit 1
fi

# O=dev
if ! subj_has O dev; then
  echo "FAIL: CSR subject missing O=dev (got: $SUBJECT)"
  exit 1
fi

# O=ops
if ! subj_has O ops; then
  echo "FAIL: CSR subject missing O=ops (got: $SUBJECT)"
  exit 1
fi

# The CSR must be made from alice.key (same public key)
CSR_PUB=$(openssl req -in "$CSR" -noout -pubkey 2>/dev/null)
KEY_PUB=$(openssl pkey -in /opt/cks-pki/alice.key -pubout 2>/dev/null)
if [[ -z "$CSR_PUB" || "$CSR_PUB" != "$KEY_PUB" ]]; then
  echo "FAIL: $CSR is not made from the key /opt/cks-pki/alice.key"
  exit 1
fi

echo "PASS: alice.csr has correct subject CN=alice O=dev O=ops"
