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

if ! grep -q '\-\-profiling=false' /etc/kubernetes/manifests/kube-controller-manager.yaml; then
  echo "FAIL: --profiling=false not found in kube-controller-manager manifest"
  exit 1
fi

if [[ ! -f /opt/cks3-cis/controller-manager-profiling.txt ]]; then
  echo "FAIL: /opt/cks3-cis/controller-manager-profiling.txt is missing"
  exit 1
fi

if ! grep -q 'profiling' /opt/cks3-cis/controller-manager-profiling.txt; then
  echo "FAIL: controller-manager-profiling.txt does not contain profiling flag"
  exit 1
fi

if [[ ! -f /opt/cks3-cis/controller-manager-sa-creds.txt ]]; then
  echo "FAIL: /opt/cks3-cis/controller-manager-sa-creds.txt is missing"
  exit 1
fi

if ! grep -q 'service-account-credentials' /opt/cks3-cis/controller-manager-sa-creds.txt; then
  echo "FAIL: controller-manager-sa-creds.txt does not contain the flag line"
  exit 1
fi

if ! flag_ok /etc/kubernetes/manifests/kube-controller-manager.yaml kube-controller-manager --profiling false; then
  echo "FAIL: the kube-controller-manager command list does not set --profiling=false (comment, wrong place or a second value)"
  exit 1
fi

if ! flag_ok /etc/kubernetes/manifests/kube-controller-manager.yaml kube-controller-manager --use-service-account-credentials true; then
  echo "FAIL: the kube-controller-manager command list does not set --use-service-account-credentials=true"
  exit 1
fi

if ! grep -q -- '--profiling=false' /opt/cks3-cis/controller-manager-profiling.txt 2>/dev/null; then
  echo "FAIL: controller-manager-profiling.txt does not contain the line --profiling=false"
  exit 1
fi

if ! grep -q -- '--use-service-account-credentials=true' /opt/cks3-cis/controller-manager-sa-creds.txt 2>/dev/null; then
  echo "FAIL: controller-manager-sa-creds.txt does not contain the line --use-service-account-credentials=true"
  exit 1
fi

echo "PASS: --profiling=false set on controller-manager; both flag files saved"
