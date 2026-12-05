#!/usr/bin/env bash
set -eo pipefail
R=/opt/release-check
D=$R/downloads
K=/var/lib/k16s/tasks
rm -rf "$R"; mkdir -p "$D" "$K"

cp /usr/bin/kubectl "$D/kubectl"
cp /usr/bin/kubelet "$D/kubelet"
cp /usr/bin/kubeadm "$D/kubeadm"
# Stand-ins for binaries that are not on this host (fixed content, same size class).
for b in kube-proxy kube-scheduler; do
  head -c 8388608 < <(yes "k16s-$b-stand-in") > "$D/$b"
done
chmod 755 "$D"/*

# Official list: hashes of the good files, with the paths of the release tarball
# (so the names do not match the local files one to one).
h() { sha512sum "$D/$1" | cut -d' ' -f1; }
{
  echo "$(h kubeadm)  kubernetes/server/bin/kubeadm"
  echo "$(h kube-scheduler)  kubernetes/server/bin/kube-scheduler"
  echo "$(h kubectl)  kubernetes/client/bin/kubectl"
  echo "$(h kubelet)  kubernetes/node/bin/kubelet"
  echo "$(h kube-proxy)  kubernetes/node/bin/kube-proxy"
} > "$R/sha512-official.txt"
cp "$R/sha512-official.txt" "$K/m3-02-official.txt"

# Tamper two downloads after the official list was taken.
printf '\x00k16s' >> "$D/kubelet"
printf '\x00k16s' >> "$D/kube-proxy"

# The copy in use: a tampered kubectl (still runs, trailing bytes are ignored).
cp "$D/kubectl" /usr/local/bin/ci-kubectl
printf '\x00k16s-mirror' >> /usr/local/bin/ci-kubectl
chmod 755 /usr/local/bin/ci-kubectl

# State of the downloads after setup, for the "do not change" guard.
(cd "$D" && sha512sum kubectl kubelet kubeadm kube-proxy kube-scheduler) > "$K/m3-02-downloads.txt"
chmod 600 "$K"/m3-02-*.txt
echo "Environment ready: binaries in $D, official list $R/sha512-official.txt, /usr/local/bin/ci-kubectl"
