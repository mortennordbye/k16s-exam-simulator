#!/usr/bin/env bash
# Reference solution for cks-real-3/06-encryption-key-rotation
export KUBECONFIG=/etc/kubernetes/admin.conf
C=/etc/kubernetes/enc/encryption.yaml
M=/etc/kubernetes/manifests/kube-apiserver.yaml
ETCD=(etcdctl --endpoints=https://127.0.0.1:2379 --cacert=/etc/kubernetes/pki/etcd/ca.crt
      --cert=/etc/kubernetes/pki/apiserver-etcd-client.crt --key=/etc/kubernetes/pki/apiserver-etcd-client.key)
wait_api() { local old="$1"; for i in $(seq 1 180); do new=$(pgrep -xo kube-apiserver); [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1 && return 0; sleep 1; done; echo "apiserver not back"; }

cp "$C" /root/encryption.yaml.bak
python3 - "$C" "$(head -c 32 /dev/urandom | base64)" <<'PY'
import sys, yaml
C, new = sys.argv[1:3]
d = yaml.safe_load(open(C))
r = [x for x in d["resources"] if "secrets" in x["resources"]][0]
p = [x for x in r["providers"] if "aescbc" in x][0]
p["aescbc"]["keys"] = [{"name": "key2", "secret": new}] + [k for k in p["aescbc"]["keys"] if k["name"] != "key2"]
r["providers"] = [p] + [x for x in r["providers"] if x is not p]
open(C, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
cat "$C"

# Restart kube-apiserver: the manifest is unchanged, so move it out and back.
OLD=$(pgrep -xo kube-apiserver)
mv "$M" /root/kube-apiserver.yaml
for i in $(seq 1 60); do pgrep -xo kube-apiserver >/dev/null || break; sleep 1; done
mv /root/kube-apiserver.yaml "$M"
wait_api "$OLD"
kubectl get --raw=/readyz; echo

kubectl -n treasury get secrets -o json | kubectl replace -f -
for s in bank-api-key ledger-db signing-key; do
  printf '%s: ' "$s"; "${ETCD[@]}" get "/registry/secrets/treasury/$s" --print-value-only | head -c 22; echo
done
