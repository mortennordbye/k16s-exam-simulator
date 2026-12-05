#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

# Falco is installed by provision/profiles/cks.sh (modern eBPF, service falco).
if ! command -v falco >/dev/null || [[ ! -f /etc/systemd/system/falco.service ]]; then
  echo "falco is not installed: run provision/profiles/cks.sh" >&2
  exit 1
fi

K=/var/lib/k16s/tasks
mkdir -p "$K" /var/log/falco
# Keep a clean copy of /etc/falco from the first run; reset to it on every setup.
[[ -d "$K/falco-etc.orig" ]] || cp -a /etc/falco "$K/falco-etc.orig"
rm -rf /etc/falco && cp -a "$K/falco-etc.orig" /etc/falco
rm -f /var/log/falco/webshop-alerts.log
systemctl restart falco
pod() { # namespace name
  kubectl create namespace "$1" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata:
  name: $2
  namespace: $1
spec:
  nodeName: controlplane
  containers:
  - name: $2
    image: nginx:1.27-alpine
EOF
}
pod webshop storefront
pod backoffice inventory
kubectl -n webshop wait --for=condition=Ready pod/storefront --timeout=40s >/dev/null || true
kubectl -n backoffice wait --for=condition=Ready pod/inventory --timeout=40s >/dev/null || true
echo "Environment ready: Falco runs with its default configuration, pods webshop/storefront and backoffice/inventory"
