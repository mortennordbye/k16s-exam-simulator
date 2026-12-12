#!/usr/bin/env bash
# Wrong answer for cks-real-4/07-encryption-at-rest-vault: identity is the first provider, so
# new writes stay plain text, and the existing secrets are not written again
export KUBECONFIG=/etc/kubernetes/admin.conf

wait_api() { local old="$1"; for i in $(seq 1 180); do new=$(pgrep -xo kube-apiserver); [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1 && return 0; sleep 1; done; echo "apiserver not back"; }

mkdir -p /etc/kubernetes/secure
C=/etc/kubernetes/secure/enc-config.yaml
# Keep a key that the apiserver may already use, else make a new random 32-byte key.
KEY=$(python3 -c 'import yaml,sys
d=yaml.safe_load(open(sys.argv[1]))
for r in d["resources"]:
  for p in r["providers"]:
    if "aescbc" in p: print(p["aescbc"]["keys"][0]["secret"]); sys.exit()' "$C" 2>/dev/null)
[ -n "$KEY" ] || KEY=$(head -c 32 /dev/urandom | base64)
BEFORE=$(md5sum "$C" 2>/dev/null)
cat > "$C" <<Y
apiVersion: apiserver.config.k8s.io/v1
kind: EncryptionConfiguration
resources:
- resources:
  - secrets
  providers:
  - identity: {}
  - aescbc:
      keys:
      - name: k4key
        secret: $KEY
Y
cp /etc/kubernetes/manifests/kube-apiserver.yaml /root/kube-apiserver.yaml.bak
OLD=$(pgrep -xo kube-apiserver)
CHANGED=$(python3 - <<'PY'
import yaml
M = "/etc/kubernetes/manifests/kube-apiserver.yaml"
d = yaml.safe_load(open(M)); c = d["spec"]["containers"][0]; ch = False
f = "--encryption-provider-config=/etc/kubernetes/secure/enc-config.yaml"
if f not in c["command"]:
    c["command"] = [x for x in c["command"] if not x.startswith("--encryption-provider-config")] + [f]; ch = True
if not any(m["mountPath"] == "/etc/kubernetes/secure" for m in c.get("volumeMounts", [])):
    c.setdefault("volumeMounts", []).append({"name": "enc-secure", "mountPath": "/etc/kubernetes/secure", "readOnly": True}); ch = True
if not any(v["name"] == "enc-secure" for v in d["spec"].get("volumes", [])):
    d["spec"].setdefault("volumes", []).append({"name": "enc-secure", "hostPath": {"path": "/etc/kubernetes/secure", "type": "DirectoryOrCreate"}}); ch = True
if ch:
    open(M, "w").write(yaml.safe_dump(d, sort_keys=False))
print("yes" if ch else "no")
PY
)
if [ "$CHANGED" = yes ]; then
  wait_api "$OLD"
elif [ "$BEFORE" != "$(md5sum "$C")" ]; then
  # Manifest already set: restart the apiserver container so it reads the new file.
  crictl stop $(crictl ps --name kube-apiserver -q) >/dev/null
  wait_api "$OLD"
fi
kubectl get --raw=/readyz; echo

