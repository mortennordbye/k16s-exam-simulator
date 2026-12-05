#!/usr/bin/env bash
# Wrong answer for cks-real-3/06-encryption-key-rotation: adds key2 AFTER key1, so the apiserver
# still encrypts with key1 (restart and rewrite are done)
export KUBECONFIG=/etc/kubernetes/admin.conf
C=/etc/kubernetes/enc/encryption.yaml
M=/etc/kubernetes/manifests/kube-apiserver.yaml
wait_api() { local old="$1"; for i in $(seq 1 180); do new=$(pgrep -xo kube-apiserver); [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1 && return 0; sleep 1; done; echo "apiserver not back"; }

python3 - "$C" "$(head -c 32 /dev/urandom | base64)" <<'PY'
import sys, yaml
C, new = sys.argv[1:3]
d = yaml.safe_load(open(C))
r = [x for x in d["resources"] if "secrets" in x["resources"]][0]
p = [x for x in r["providers"] if "aescbc" in x][0]
p["aescbc"]["keys"] = [k for k in p["aescbc"]["keys"] if k["name"] != "key2"] + [{"name": "key2", "secret": new}]
open(C, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
OLD=$(pgrep -xo kube-apiserver)
mv "$M" /root/kube-apiserver.yaml
for i in $(seq 1 60); do pgrep -xo kube-apiserver >/dev/null || break; sleep 1; done
mv /root/kube-apiserver.yaml "$M"
wait_api "$OLD"
kubectl -n treasury get secrets -o json | kubectl replace -f -
