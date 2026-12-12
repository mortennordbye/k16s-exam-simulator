#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl create namespace apparmor-lab --dry-run=client -o yaml | kubectl apply -f -
# Remove an earlier attempt, including its ReplicaSets and pods.
kubectl -n apparmor-lab delete deployment guard --ignore-not-found >/dev/null
kubectl -n apparmor-lab delete rs,pods -l app=guard --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
mkdir -p /opt/course/apparmor
cat > /opt/course/apparmor/web-guard <<'AA'
#include <tunables/global>

profile k16s-web-guard flags=(attach_disconnected,mediate_deleted) {
  #include <abstractions/base>

  file,
  network,
  capability,
  signal,
  ptrace,

  deny /etc/** w,
  deny /usr/** w,
}
AA
# Unload the profile if an earlier run loaded it.
if aa-status 2>/dev/null | grep -qw k16s-web-guard; then
  apparmor_parser -R /opt/course/apparmor/web-guard >/dev/null 2>&1 || true
fi
echo "Environment ready: profile file /opt/course/apparmor/web-guard (not loaded)"
