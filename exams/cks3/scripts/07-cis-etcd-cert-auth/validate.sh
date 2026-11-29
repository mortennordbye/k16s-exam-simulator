#!/usr/bin/env bash
set -eo pipefail

# flag_ok MANIFEST CONTAINER FLAG VALUE: the flag is in the command/args list
# of the container (not in a comment) and every copy of it has VALUE.
flag_ok() {
python3 - "$@" <<'PY'
import sys, yaml
path, cname, flag, want = sys.argv[1:5]
try:
    d = yaml.safe_load(open(path))
    cs = d["spec"]["containers"]
    c = next((c for c in cs if c.get("name") == cname), cs[0])
    args = [str(a) for a in (c.get("command") or []) + (c.get("args") or [])]
except Exception:
    sys.exit(1)
vals = [a.split("=", 1)[1] if "=" in a else "true" for a in args if a == flag or a.startswith(flag + "=")]
sys.exit(0 if vals and all(v == want for v in vals) else 1)
PY
}

if ! grep -q '\-\-client-cert-auth=true' /etc/kubernetes/manifests/etcd.yaml; then
  echo "FAIL: --client-cert-auth=true not found in etcd manifest"
  exit 1
fi

if ! grep -q '\-\-peer-client-cert-auth=true' /etc/kubernetes/manifests/etcd.yaml; then
  echo "FAIL: --peer-client-cert-auth=true not found in etcd manifest"
  exit 1
fi

if [[ ! -f /opt/cks3-cis/etcd-cert-auth.txt ]]; then
  echo "FAIL: /opt/cks3-cis/etcd-cert-auth.txt is missing"
  exit 1
fi

if ! grep -q 'client-cert-auth' /opt/cks3-cis/etcd-cert-auth.txt; then
  echo "FAIL: etcd-cert-auth.txt does not contain the client-cert-auth flag"
  exit 1
fi

if ! grep -q 'peer-client-cert-auth' /opt/cks3-cis/etcd-cert-auth.txt; then
  echo "FAIL: etcd-cert-auth.txt does not contain the peer-client-cert-auth flag"
  exit 1
fi

if ! flag_ok /etc/kubernetes/manifests/etcd.yaml etcd --client-cert-auth true; then
  echo "FAIL: the etcd command list does not set --client-cert-auth=true (comment, wrong place or a second value)"
  exit 1
fi

if ! flag_ok /etc/kubernetes/manifests/etcd.yaml etcd --peer-client-cert-auth true; then
  echo "FAIL: the etcd command list does not set --peer-client-cert-auth=true (comment, wrong place or a second value)"
  exit 1
fi

if ! grep -q -- '--client-cert-auth=true' /opt/cks3-cis/etcd-cert-auth.txt 2>/dev/null; then
  echo "FAIL: etcd-cert-auth.txt does not contain the line --client-cert-auth=true"
  exit 1
fi

if ! grep -q -- '--peer-client-cert-auth=true' /opt/cks3-cis/etcd-cert-auth.txt 2>/dev/null; then
  echo "FAIL: etcd-cert-auth.txt does not contain the line --peer-client-cert-auth=true"
  exit 1
fi

echo "PASS: etcd has --client-cert-auth=true and --peer-client-cert-auth=true; both flag lines saved"
