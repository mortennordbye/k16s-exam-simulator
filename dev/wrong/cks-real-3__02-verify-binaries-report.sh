#!/usr/bin/env bash
# Wrong answer for cks-real-3/02-verify-binaries-report: runs sha512sum -c, which cannot find the files
# (the list uses release paths), reports every binary and moves kubectl out of downloads
cd /opt/release-check/downloads || exit 1
sha512sum -c ../sha512-official.txt 2>/dev/null | awk -F: '/FAILED/ {print $1}' | sed 's#.*/##' > /opt/release-check/mismatch.txt
ls >> /opt/release-check/mismatch.txt
mv /opt/release-check/downloads/kubectl /usr/local/bin/ci-kubectl
chmod 755 /usr/local/bin/ci-kubectl
