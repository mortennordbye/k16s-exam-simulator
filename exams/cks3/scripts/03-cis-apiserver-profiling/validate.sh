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

if ! grep -q '\-\-profiling=false' /etc/kubernetes/manifests/kube-apiserver.yaml; then
  echo "FAIL: --profiling=false not found in kube-apiserver manifest"
  exit 1
fi

if [[ ! -f /opt/cks3-cis/apiserver-profiling.txt ]]; then
  echo "FAIL: /opt/cks3-cis/apiserver-profiling.txt is missing"
  exit 1
fi

if ! grep -q 'profiling' /opt/cks3-cis/apiserver-profiling.txt; then
  echo "FAIL: apiserver-profiling.txt does not contain the profiling flag line"
  exit 1
fi

if ! flag_ok /etc/kubernetes/manifests/kube-apiserver.yaml kube-apiserver --profiling false; then
  echo "FAIL: the kube-apiserver command list does not set --profiling=false (comment, wrong place or a second value)"
  exit 1
fi

if ! ps -C kube-apiserver -o args= 2>/dev/null | grep -qE '(^| )--profiling=false( |$)'; then
  echo "FAIL: the running kube-apiserver does not use --profiling=false (not restarted or not running)"
  exit 1
fi

if ! grep -q -- '--profiling=false' /opt/cks3-cis/apiserver-profiling.txt 2>/dev/null; then
  echo "FAIL: apiserver-profiling.txt does not contain the line --profiling=false"
  exit 1
fi

echo "PASS: --profiling=false is set in kube-apiserver manifest and flag line is saved"
