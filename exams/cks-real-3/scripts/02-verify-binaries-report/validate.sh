#!/usr/bin/env bash
R=/opt/release-check
D=$R/downloads
K=/var/lib/k16s/tasks
OUT=$R/mismatch.txt

# Names in the report: one per line, a path prefix is allowed.
NAMES=$(sed -e 's/[[:space:]]//g' -e 's#.*/##' "$OUT" 2>/dev/null | grep -v '^$' | sort -u)

if ! { grep -qx kubelet <<<"$NAMES" && grep -qx kube-proxy <<<"$NAMES"; }; then
  echo "FAIL: $OUT must list every binary whose checksum does not match the official one"
  exit 1
fi

if [[ ! -f "$OUT" ]] || grep -qvxE 'kubelet|kube-proxy' <<<"$NAMES"; then
  echo "FAIL: $OUT lists a binary whose checksum matches the official one (or the file is missing)"
  exit 1
fi

GOOD=$(awk '$2 ~ /\/kubectl$/ {print $1}' "$K/m3-02-official.txt")
NOW=$(sha512sum /usr/local/bin/ci-kubectl 2>/dev/null | cut -d' ' -f1)
if [[ -z "$GOOD" || "$NOW" != "$GOOD" || ! -x /usr/local/bin/ci-kubectl ]]; then
  echo "FAIL: /usr/local/bin/ci-kubectl is not an executable exact copy of the official kubectl"
  exit 1
fi

if ! (cd "$D" 2>/dev/null && sha512sum -c --quiet "$K/m3-02-downloads.txt" >/dev/null 2>&1); then
  echo "FAIL: files in $D were changed or deleted"
  exit 1
fi

echo "PASS: mismatches reported and ci-kubectl replaced with the official binary"
