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

if ! grep -q '\-\-anonymous-auth=false' /etc/kubernetes/manifests/kube-apiserver.yaml; then
  echo "FAIL: --anonymous-auth=false not found in kube-apiserver manifest"
  exit 1
fi

if [[ ! -f /opt/cks3-cis/apiserver-anon.txt ]]; then
  echo "FAIL: /opt/cks3-cis/apiserver-anon.txt is missing"
  exit 1
fi

if ! grep -q 'anonymous-auth' /opt/cks3-cis/apiserver-anon.txt; then
  echo "FAIL: apiserver-anon.txt does not contain the anonymous-auth flag line"
  exit 1
fi

if ! flag_ok /etc/kubernetes/manifests/kube-apiserver.yaml kube-apiserver --anonymous-auth false; then
  echo "FAIL: the kube-apiserver command list does not set --anonymous-auth=false (comment, wrong place or a second value)"
  exit 1
fi

if ! grep -q -- '--anonymous-auth=false' /opt/cks3-cis/apiserver-anon.txt 2>/dev/null; then
  echo "FAIL: apiserver-anon.txt does not contain the line --anonymous-auth=false"
  exit 1
fi

echo "PASS: --anonymous-auth=false is set in kube-apiserver manifest and flag line is saved"
