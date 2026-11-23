#!/usr/bin/env bash
set -eo pipefail

if [[ ! -s /opt/cks3-pki/etcd-subject-issuer.txt ]]; then
  echo "FAIL: /opt/cks3-pki/etcd-subject-issuer.txt is missing or empty"
  exit 1
fi

if ! grep -qi 'subject' /opt/cks3-pki/etcd-subject-issuer.txt; then
  echo "FAIL: etcd-subject-issuer.txt does not contain a Subject line"
  exit 1
fi

if ! grep -qi 'issuer' /opt/cks3-pki/etcd-subject-issuer.txt; then
  echo "FAIL: etcd-subject-issuer.txt does not contain an Issuer line"
  exit 1
fi

ACTUAL_SUBJECT=$(openssl x509 -in /opt/cks3-pki/etcd.crt -noout -subject 2>/dev/null | sed 's/subject=//' | tr -d ' ')
FILE_CONTENT=$(tr -d ' ' < /opt/cks3-pki/etcd-subject-issuer.txt)
if ! echo "$FILE_CONTENT" | grep -qi 'etcd-server'; then
  echo "FAIL: etcd-subject-issuer.txt does not contain the correct Subject CN (etcd-server)"
  exit 1
fi

if ! echo "$FILE_CONTENT" | grep -qi 'etcd-ca'; then
  echo "FAIL: etcd-subject-issuer.txt does not contain the correct Issuer CN (etcd-ca)"
  exit 1
fi

# The Subject line must hold the real subject and the Issuer line the real
# issuer (every RDN, any order or spacing).
R=$(python3 - <<'PY' 2>/dev/null
import subprocess
def rdns(opt):
    out = subprocess.check_output(["openssl", "x509", "-in", "/opt/cks3-pki/etcd.crt", "-noout", opt, "-nameopt", "RFC2253"], text=True)
    return [p.lower().replace(" ", "") for p in out.strip().split("=", 1)[1].split(",")]
want_s, want_i = rdns("-subject"), rdns("-issuer")
lines = [l.lower().replace(" ", "") for l in open("/opt/cks3-pki/etcd-subject-issuer.txt")]
s_ok = any("subject" in l and all(r in l for r in want_s) for l in lines)
i_ok = any("issuer" in l and all(r in l for r in want_i) for l in lines)
print("ok" if s_ok and i_ok else "bad")
PY
)
if [[ "$R" != "ok" ]]; then
  echo "FAIL: the Subject line or the Issuer line in etcd-subject-issuer.txt does not match the certificate (CN and O)"
  exit 1
fi

echo "PASS: etcd-subject-issuer.txt contains correct Subject (etcd-server) and Issuer (etcd-ca)"
