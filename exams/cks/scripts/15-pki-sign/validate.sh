#!/usr/bin/env bash
set -eo pipefail

CA_CERT="/opt/cks-pki/ca.crt"
APP_CERT="/opt/cks-pki/app.crt"

if [[ ! -f "$APP_CERT" ]]; then
  echo "FAIL: signed certificate not found at $APP_CERT"
  exit 1
fi

# Verify certificate is valid PEM
if ! openssl x509 -in "$APP_CERT" -noout 2>/dev/null; then
  echo "FAIL: $APP_CERT is not a valid PEM certificate"
  exit 1
fi

# Verify chain
VERIFY=$(openssl verify -CAfile "$CA_CERT" "$APP_CERT" 2>&1)
if ! echo "$VERIFY" | grep -q ": OK"; then
  echo "FAIL: certificate does not verify against CA: $VERIFY"
  exit 1
fi

# Check CN=app.svc
SUBJECT=$(openssl x509 -in "$APP_CERT" -noout -subject 2>/dev/null)
if ! echo "$SUBJECT" | grep -q "CN\s*=\s*app\.svc\|CN = app.svc"; then
  echo "FAIL: certificate subject missing CN=app.svc (got: $SUBJECT)"
  exit 1
fi

# Check validity is at least 300 days (allowing for slight clock drift vs 365)
END_DATE=$(openssl x509 -in "$APP_CERT" -noout -enddate 2>/dev/null | cut -d= -f2)
END_EPOCH=$(date -d "$END_DATE" +%s 2>/dev/null || python3 -c "from datetime import datetime; print(int(datetime.strptime('$END_DATE','%b %d %H:%M:%S %Y %Z').timestamp()))")
NOW_EPOCH=$(date +%s)
DAYS=$(( (END_EPOCH - NOW_EPOCH) / 86400 ))
if (( DAYS < 300 )); then
  echo "FAIL: certificate expires in $DAYS days, expected ~365"
  exit 1
fi

# Validity period must be 365 days (notAfter - notBefore), not 30 or 3650
if ! openssl x509 -in "$APP_CERT" -noout -startdate -enddate 2>/dev/null | python3 -c "
import sys
from datetime import datetime
v={}
for l in sys.stdin:
  k,_,d=l.strip().partition('=')
  v[k]=datetime.strptime(' '.join(d.split()[:4]),'%b %d %H:%M:%S %Y')
days=(v['notAfter']-v['notBefore']).total_seconds()/86400
assert 364<=days<=366, days
print('ok')
" 2>/dev/null | grep -q ok; then
  echo "FAIL: $APP_CERT validity period is not 365 days"
  exit 1
fi

# The certificate must be made from app.csr (same public key)
CRT_PUB=$(openssl x509 -in "$APP_CERT" -noout -pubkey 2>/dev/null)
CSR_PUB=$(openssl req -in /opt/cks-pki/app.csr -noout -pubkey 2>/dev/null)
if [[ -z "$CRT_PUB" || "$CRT_PUB" != "$CSR_PUB" ]]; then
  echo "FAIL: $APP_CERT is not signed from /opt/cks-pki/app.csr (public key differs)"
  exit 1
fi

echo "PASS: app.crt is signed by the CA, has CN=app.svc, valid for ~$DAYS days"
