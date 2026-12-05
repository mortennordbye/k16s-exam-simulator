#!/usr/bin/env bash
# Start state: kube-apiserver encrypts secrets with /etc/kubernetes/enc/encryption.yaml,
# provider aescbc with the single key key1, identity last. Works on a cluster without
# encryption, after Mock 1 task 09 / drill b02 (same file), and after a solved run of
# this task (key2 first): data written with other keys is rewritten with key1 first,
# then the unused keys are removed from the file. At most one kube-apiserver restart.
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
M=/etc/kubernetes/manifests/kube-apiserver.yaml
C=/etc/kubernetes/enc/encryption.yaml
K=/var/lib/k16s/tasks
ETCD=(etcdctl --endpoints=https://127.0.0.1:2379 --cacert=/etc/kubernetes/pki/etcd/ca.crt
      --cert=/etc/kubernetes/pki/apiserver-etcd-client.crt --key=/etc/kubernetes/pki/apiserver-etcd-client.key)
START=$SECONDS
mkdir -p /etc/kubernetes/enc "$K"

# Wait until kubelet has started a new kube-apiserver process and it is ready.
wait_apiserver_restart() {
  local old="$1" new
  for _ in $(seq 1 90); do
    new=$(pgrep -xo kube-apiserver || true)
    if [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  echo "warning: kube-apiserver did not come back in time" >&2
  return 0
}

# Etcd prefix of a stored secret, for example k8s:enc:aescbc:v1:key1 (empty when plain).
stored() { "${ETCD[@]}" get "/registry/secrets/$1" --print-value-only 2>/dev/null | head -c 22 | tr -d '\0' || true; }

# 1. Write the config with key1 first (other keys stay readable) and point the
#    apiserver at it. Prints MANIFEST=yes|no CONFIG=yes|no EXTRA=yes|no.
STATE=$(python3 - "$M" "$C" "$K/m3-06-key1" <<'PY'
import sys, os, yaml, base64, json
M, C, KEYFILE = sys.argv[1:4]
man = yaml.safe_load(open(M))
c = man["spec"]["containers"][0]
cur = [x.split("=", 1)[1] for x in c["command"] if x.startswith("--encryption-provider-config=")]
old = None
if cur and os.path.exists(cur[-1]):
    try:
        old = yaml.safe_load(open(cur[-1]))
    except Exception:
        old = None
res = (old or {}).get("resources") or []
key1, others, other_provs = None, [], []
rest = []
first = next((i for i, x in enumerate(res) if "secrets" in (x.get("resources") or [])), None)
for i, r in enumerate(res):
    if i == first:
        # The first entry that names secrets is the one the apiserver uses for them.
        for p in r.get("providers") or []:
            if "aescbc" in p:
                for k in p["aescbc"].get("keys") or []:
                    if k.get("name") == "key1" and key1 is None:
                        key1 = k["secret"]
                    else:
                        others.append(k)
            elif "identity" in p:
                pass
            else:
                other_provs.append(p)
        left = [x for x in r["resources"] if x != "secrets"]
        if left:
            rest.append(dict(r, resources=left))
    else:
        rest.append(r)
if key1 is None:
    key1 = base64.b64encode(os.urandom(32)).decode()
provs = [{"aescbc": {"keys": [{"name": "key1", "secret": key1}] + others}}] + other_provs + [{"identity": {}}]
new = {"apiVersion": "apiserver.config.k8s.io/v1", "kind": "EncryptionConfiguration",
       "resources": [{"resources": ["secrets"], "providers": provs}] + rest}
new = json.loads(json.dumps(new))  # no shared objects, so no YAML anchors
try:
    ondisk = yaml.safe_load(open(C))
except Exception:
    ondisk = None
config = "no"
if ondisk != new:
    open(C, "w").write(yaml.safe_dump(new, sort_keys=False))
    config = "yes"
os.chmod(C, 0o600)
open(KEYFILE, "w").write(key1 + "\n")
os.chmod(KEYFILE, 0o600)

# Manifest: flag, mount and volume for /etc/kubernetes/enc.
before = yaml.safe_dump(man)
flag = "--encryption-provider-config=" + C
c["command"] = [x for x in c["command"] if not x.startswith("--encryption-provider-config=")] + [flag]
mounts = c.setdefault("volumeMounts", [])
D = os.path.dirname(C)
if not any(C.startswith(m["mountPath"].rstrip("/") + "/") for m in mounts):
    names = {v["name"] for v in man["spec"].get("volumes", [])}
    name = "enc" if "enc" not in names else "k16s-enc"
    mounts.append({"name": name, "mountPath": D, "readOnly": True})
    man["spec"].setdefault("volumes", []).append(
        {"name": name, "hostPath": {"path": D, "type": "DirectoryOrCreate"}})
manifest = "no"
if yaml.safe_dump(man) != before:
    open(M, "w").write(yaml.safe_dump(man, default_flow_style=False, sort_keys=False))
    manifest = "yes"
extra = "yes" if (others or other_provs) else "no"
print("MANIFEST=%s CONFIG=%s EXTRA=%s" % (manifest, config, extra))
PY
)
eval "$STATE"
echo "state: $STATE"

# Restart kube-apiserver through the manifest: a changed annotation gives a new
# static pod (no crash loop back-off, unlike stopping the container).
restart_apiserver() {
  python3 - "$M" <<'PY'
import sys, yaml, time
M = sys.argv[1]
d = yaml.safe_load(open(M))
d["metadata"].setdefault("annotations", {})["k16s/restarted-at"] = str(int(time.time()))
open(M, "w").write(yaml.safe_dump(d, default_flow_style=False, sort_keys=False))
PY
}

RESTARTED=no
OLD=$(pgrep -xo kube-apiserver || true)
if [[ "$MANIFEST" == "yes" ]]; then
  wait_apiserver_restart "$OLD"; RESTARTED=yes
elif [[ "$CONFIG" == "yes" ]]; then
  restart_apiserver; wait_apiserver_restart "$OLD"; RESTARTED=yes
else
  # File already right: check that the running apiserver uses it.
  PROBE="k16s-enc-probe-$RANDOM"
  kubectl -n default create secret generic "$PROBE" --from-literal=k=v >/dev/null 2>&1 || true
  P=$(stored "default/$PROBE")
  kubectl -n default delete secret "$PROBE" --ignore-not-found >/dev/null 2>&1 || true
  if [[ "$P" != "k8s:enc:aescbc:v1:key1" ]]; then
    restart_apiserver; wait_apiserver_restart "$OLD"; RESTARTED=yes
  fi
fi

# 2. Other keys were in the file: write every secret again with key1, then remove
#    the keys that no stored secret uses any more (no restart needed for that).
#    The rewrite is needed (key1 must encrypt the stored data); the key cleanup is
#    cosmetic, so it is skipped when the time is short (the server allows 120 s).
if [[ "$EXTRA" == "yes" ]] && (( SECONDS - START < 85 )); then
  timeout 25 bash -c 'for _ in 1 2; do kubectl get secrets -A -o json | kubectl replace -f - >/dev/null 2>&1 && exit 0; done; exit 1' || \
    echo "warning: not all secrets were written again with key1" >&2
elif [[ "$EXTRA" == "yes" ]]; then
  echo "warning: no time left to write all secrets again with key1" >&2
fi
if [[ "$EXTRA" == "yes" ]] && (( SECONDS - START < 75 )); then
  "${ETCD[@]}" get /registry/secrets/ --prefix -w json 2>/dev/null | python3 -c '
import sys, json, yaml, base64
C = sys.argv[1]
used = set()
try:
    for kv in json.load(sys.stdin).get("kvs") or []:
        v = base64.b64decode(kv["value"])
        if v.startswith(b"k8s:enc:"):
            parts = v.split(b":", 5)
            used.add((parts[2].decode(errors="replace"), parts[4].decode(errors="replace")))
except Exception:
    sys.exit(0)  # cannot read etcd: keep all keys
d = yaml.safe_load(open(C))
e = d["resources"][0]
keep = []
for p in e["providers"]:
    if "aescbc" in p:
        p["aescbc"]["keys"] = [k for k in p["aescbc"]["keys"] if k["name"] == "key1" or ("aescbc", k["name"]) in used]
        keep.append(p)
    elif "identity" in p:
        keep.append(p)
    else:
        name = list(p)[0]
        if any(u[0] == name for u in used):
            keep.append(p)
e["providers"] = keep
open(C, "w").write(yaml.safe_dump(d, sort_keys=False))
print("kept keys:", [k["name"] for k in keep[0]["aescbc"]["keys"]], "other providers:", [list(p)[0] for p in keep[1:]])
' "$C" || true
fi

# 3. Task data: secrets written now are stored with key1.
kubectl create namespace treasury --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace treasury-archive --dry-run=client -o yaml | kubectl apply -f -
for s in bank-api-key ledger-db signing-key; do
  kubectl -n treasury delete secret "$s" --ignore-not-found >/dev/null
done
kubectl -n treasury-archive delete secret ledger-2025 --ignore-not-found >/dev/null
kubectl -n treasury create secret generic bank-api-key --from-literal=key=bk-2f81c7d9e4
kubectl -n treasury create secret generic ledger-db --from-literal=username=ledger --from-literal=password=L3dg3r-Tr34s
kubectl -n treasury create secret generic signing-key --from-literal=key=sig-90ab3e17
kubectl -n treasury-archive create secret generic ledger-2025 --from-literal=total=1843920.55
for s in treasury/bank-api-key treasury-archive/ledger-2025; do
  P=$(stored "$s")
  [[ "$P" == "k8s:enc:aescbc:v1:key1" ]] || echo "warning: $s is stored with prefix '$P', not k8s:enc:aescbc:v1:key1" >&2
done

# 4. An apiserver restart makes controller-manager and scheduler restart too: wait
#    for them (bounded, the server allows 120 s for a setup).
if [[ "$RESTARTED" == "yes" ]]; then
  sleep 8
  while (( SECONDS - START < 110 )); do
    R=$(kubectl -n kube-system get pods -l 'component in (kube-controller-manager,kube-scheduler)' \
         -o jsonpath='{range .items[*]}{.status.containerStatuses[0].ready}{" "}{end}' 2>/dev/null || true)
    [[ "$R" == "true true " ]] && break
    sleep 3
  done
fi
echo "Environment ready: secrets are encrypted with aescbc key1 ($C); namespace treasury has 3 secrets ($((SECONDS - START)) s)"
