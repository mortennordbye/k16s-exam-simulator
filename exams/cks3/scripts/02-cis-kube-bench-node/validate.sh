#!/usr/bin/env bash
set -eo pipefail

if [[ ! -s /opt/cks3-cis/kube-bench-node.txt ]]; then
  echo "FAIL: /opt/cks3-cis/kube-bench-node.txt is missing or empty"
  exit 1
fi

if ! grep -q "^\[INFO\]\|^\[PASS\]\|^\[FAIL\]\|^\[WARN\]" /opt/cks3-cis/kube-bench-node.txt; then
  echo "FAIL: kube-bench-node.txt does not look like kube-bench output"
  exit 1
fi

if [[ ! -f /opt/cks3-cis/kube-bench-node-fails.txt ]]; then
  echo "FAIL: /opt/cks3-cis/kube-bench-node-fails.txt is missing"
  exit 1
fi

# Verify every line in the fails file corresponds to an actual FAIL in the output
while IFS= read -r id; do
  [[ -z "$id" ]] && continue
  if ! grep -q "^\[FAIL\].*${id}" /opt/cks3-cis/kube-bench-node.txt; then
    echo "FAIL: ID '$id' in kube-bench-node-fails.txt not found as a FAIL in kube-bench-node.txt"
    exit 1
  fi
done < /opt/cks3-cis/kube-bench-node-fails.txt

ACTUAL=$(grep -c '^\[FAIL\]' /opt/cks3-cis/kube-bench-node.txt || true)
SAVED=$(grep -c '[0-9]' /opt/cks3-cis/kube-bench-node-fails.txt 2>/dev/null || true)
if [[ "$ACTUAL" != "$SAVED" ]]; then
  echo "FAIL: fails file has $SAVED entries but output has $ACTUAL FAIL lines"
  exit 1
fi

if ! grep -q '^\[INFO\] 4 ' /opt/cks3-cis/kube-bench-node.txt; then
  echo "FAIL: kube-bench-node.txt has no node (section 4) checks; use --targets node"
  exit 1
fi

if grep -q '^\[INFO\] 1 ' /opt/cks3-cis/kube-bench-node.txt; then
  echo "FAIL: kube-bench-node.txt also has master (section 1) checks; run only --targets node"
  exit 1
fi

if ! grep -q '^== Summary node ==' /opt/cks3-cis/kube-bench-node.txt; then
  echo "FAIL: kube-bench-node.txt is not the full output (no '== Summary node ==' line)"
  exit 1
fi

if grep -vE '^[[:space:]]*$|^[[:space:]]*[0-9]+(\.[0-9]+)+[[:space:]]*$' /opt/cks3-cis/kube-bench-node-fails.txt 2>/dev/null | grep -q . \
   || [[ ! -f /opt/cks3-cis/kube-bench-node-fails.txt ]]; then
  echo "FAIL: kube-bench-node-fails.txt must hold only numeric check IDs (e.g. 4.2.1), one per line"
  exit 1
fi

WANT_IDS=$(grep '^\[FAIL\]' /opt/cks3-cis/kube-bench-node.txt 2>/dev/null | awk '{print $2}' | sort -u)
GOT_IDS=$(tr -d ' \t\r' < /opt/cks3-cis/kube-bench-node-fails.txt 2>/dev/null | grep -v '^$' | sort -u)
if [[ ! -f /opt/cks3-cis/kube-bench-node-fails.txt || "$WANT_IDS" != "$GOT_IDS" ]]; then
  echo "FAIL: the IDs in kube-bench-node-fails.txt are not exactly the FAIL check IDs of kube-bench-node.txt"
  exit 1
fi

echo "PASS: kube-bench node output saved; all $SAVED FAIL IDs recorded correctly"
