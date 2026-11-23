#!/usr/bin/env bash
set -eo pipefail

if [[ ! -f /opt/cks2-pki/embedded-ca-dates.txt ]]; then
  echo "FAIL: /opt/cks2-pki/embedded-ca-dates.txt not found"
  exit 1
fi

LINE_COUNT=$(grep -c '[0-9]' /opt/cks2-pki/embedded-ca-dates.txt 2>/dev/null)
LINE_COUNT=${LINE_COUNT:-0}
if (( LINE_COUNT < 2 )); then
  echo "FAIL: embedded-ca-dates.txt should have at least 2 date lines (found $LINE_COUNT with digits)"
  exit 1
fi

# Must contain both a notBefore-style and notAfter-style date
if ! grep -qi "before\|after\|not" /opt/cks2-pki/embedded-ca-dates.txt && \
   ! grep -qE "[0-9]{4}" /opt/cks2-pki/embedded-ca-dates.txt; then
  echo "FAIL: embedded-ca-dates.txt does not appear to contain certificate dates"
  exit 1
fi

# The dates must be the real dates of the embedded certificate.
# Accept the default openssl format and the ISO 8601 format (-dateopt iso_8601).
date_in_file() {
  python3 - "$1" <<'PY' 2>/dev/null
import sys, subprocess, base64
from datetime import datetime
which = sys.argv[1]
pem = base64.b64decode(open('/opt/cks2-pki/embedded-ca.b64').read())
out = subprocess.run(['openssl', 'x509', '-noout', '-' + which], input=pem, capture_output=True).stdout.decode()
val = out.strip().split('=', 1)[1]
dt = datetime.strptime(val, '%b %d %H:%M:%S %Y %Z')
txt = open('/opt/cks2-pki/embedded-ca-dates.txt').read()
forms = [val, ' '.join(val.split()), dt.strftime('%Y-%m-%d %H:%M:%SZ'), dt.strftime('%Y-%m-%dT%H:%M:%SZ')]
sys.exit(0 if any(f in txt or f in ' '.join(txt.split()) for f in forms) else 1)
PY
}

if ! date_in_file startdate; then
  echo "FAIL: embedded-ca-dates.txt does not contain the Not Before date of the embedded certificate"
  exit 1
fi

if ! date_in_file enddate; then
  echo "FAIL: embedded-ca-dates.txt does not contain the Not After date of the embedded certificate"
  exit 1
fi

echo "PASS: embedded-ca-dates.txt contains both Not Before and Not After dates"
