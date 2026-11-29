#!/usr/bin/env bash
set -eo pipefail

if [[ ! -f /opt/cks2-pki/self.crt ]]; then
  echo "FAIL: /opt/cks2-pki/self.crt not found"
  exit 1
fi

if ! openssl x509 -in /opt/cks2-pki/self.crt -noout 2>/dev/null; then
  echo "FAIL: /opt/cks2-pki/self.crt is not a valid PEM certificate"
  exit 1
fi

SUBJECT=$(openssl x509 -in /opt/cks2-pki/self.crt -noout -subject 2>/dev/null)
if ! echo "$SUBJECT" | grep -q "self-signed"; then
  echo "FAIL: certificate subject does not contain CN=self-signed (got: $SUBJECT)"
  exit 1
fi

END_DATE=$(openssl x509 -in /opt/cks2-pki/self.crt -noout -enddate 2>/dev/null | cut -d= -f2)
END_EPOCH=$(date -d "$END_DATE" +%s 2>/dev/null || python3 -c "
from datetime import datetime
print(int(datetime.strptime('$END_DATE','%b %d %H:%M:%S %Y %Z').timestamp()))
")
NOW_EPOCH=$(date +%s)
DAYS=$(( (END_EPOCH - NOW_EPOCH) / 86400 ))
if (( DAYS < 300 )); then
  echo "FAIL: certificate expires in $DAYS days, expected ~365"
  exit 1
fi

CN=$(openssl x509 -in /opt/cks2-pki/self.crt -noout -subject -nameopt multiline 2>/dev/null | sed -n 's/^ *commonName *= *//p')
if [[ "$CN" != "self-signed" ]]; then
  echo "FAIL: certificate Subject CN is not exactly self-signed (got: ${CN:-none})"
  exit 1
fi

# Validity is the time from notBefore to notAfter, not the time left.
VALID_DAYS=$(openssl x509 -in /opt/cks2-pki/self.crt -noout -startdate -enddate 2>/dev/null | python3 -c "
import sys
from datetime import datetime
d = dict(l.strip().split('=', 1) for l in sys.stdin if '=' in l)
f = lambda s: datetime.strptime(s, '%b %d %H:%M:%S %Y %Z')
print(round((f(d['notAfter']) - f(d['notBefore'])).total_seconds() / 86400))
" 2>/dev/null)
if [[ "$VALID_DAYS" != "365" ]]; then
  echo "FAIL: certificate validity is ${VALID_DAYS:-unknown} days, expected 365"
  exit 1
fi

CRT_PUB=$(openssl x509 -in /opt/cks2-pki/self.crt -noout -pubkey 2>/dev/null)
KEY_PUB=$(openssl pkey -in /opt/cks2-pki/self.key -pubout 2>/dev/null)
if [[ -z "$CRT_PUB" || "$CRT_PUB" != "$KEY_PUB" ]]; then
  echo "FAIL: certificate was not created with the key /opt/cks2-pki/self.key"
  exit 1
fi

ISSUER=$(openssl x509 -in /opt/cks2-pki/self.crt -noout -issuer 2>/dev/null | sed 's/^issuer= *//')
SUBJ=$(openssl x509 -in /opt/cks2-pki/self.crt -noout -subject 2>/dev/null | sed 's/^subject= *//')
if [[ -z "$SUBJ" || "$ISSUER" != "$SUBJ" ]] || ! openssl verify -CAfile /opt/cks2-pki/self.crt -check_ss_sig /opt/cks2-pki/self.crt >/dev/null 2>&1; then
  echo "FAIL: self.crt is not self-signed (issuer must equal subject and the signature must verify with its own key)"
  exit 1
fi

echo "PASS: self.crt is a valid self-signed certificate with CN=self-signed, valid for ~$DAYS days"
