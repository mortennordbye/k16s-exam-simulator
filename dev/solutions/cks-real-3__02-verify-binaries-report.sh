#!/usr/bin/env bash
# Reference solution for cks-real-3/02-verify-binaries-report
cd /opt/release-check/downloads || exit 1
for f in *; do
  grep -q "$(sha512sum "$f" | cut -d' ' -f1)" ../sha512-official.txt || echo "$f"
done | tee /opt/release-check/mismatch.txt
cp /opt/release-check/downloads/kubectl /usr/local/bin/ci-kubectl
chmod 755 /usr/local/bin/ci-kubectl
sha512sum /usr/local/bin/ci-kubectl
grep kubectl ../sha512-official.txt
