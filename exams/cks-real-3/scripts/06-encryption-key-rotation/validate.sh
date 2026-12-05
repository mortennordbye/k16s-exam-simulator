#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf

APISERVER_ARGS=$(ps -eo args | grep -E '^kube-apiserver ' | head -1 | tr ' ' '\n')
api_arg() { echo "$APISERVER_ARGS" | grep -E "^--$1=" | tail -1 | cut -d= -f2-; }

CONF=/etc/kubernetes/enc/encryption.yaml
KEY1=$(cat /var/lib/k16s/tasks/m3-06-key1 2>/dev/null)
ETCD="etcdctl --endpoints=https://127.0.0.1:2379 --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/apiserver-etcd-client.crt --key=/etc/kubernetes/pki/apiserver-etcd-client.key"
READY=no
kubectl get --raw=/readyz >/dev/null 2>&1 && READY=yes
stored() { $ETCD get "/registry/secrets/$1" --print-value-only 2>/dev/null | head -c 22 | tr -d '\0'; }

if [[ "$READY" != "yes" ]] || [[ "$(api_arg encryption-provider-config)" != "$CONF" ]]; then
  echo "FAIL: kube-apiserver is not ready or does not run with the encryption config $CONF"
  exit 1
fi

if ! python3 - "$CONF" "$KEY1" <<'PY' >/dev/null 2>&1
import sys, yaml, base64
d = yaml.safe_load(open(sys.argv[1]))
assert d["kind"] == "EncryptionConfiguration"
r = [x for x in d["resources"] if "secrets" in x["resources"]][0]
p = r["providers"][0]
k = p["aescbc"]["keys"][0]
assert k["name"] == "key2"
assert len(base64.b64decode(k["secret"])) == 32
assert k["secret"] != sys.argv[2]
PY
then
  echo "FAIL: in $CONF the first provider for secrets must be aescbc with a new 32-byte key named key2 as its first key"
  exit 1
fi

PROBE="rot-probe-$RANDOM"
if [[ "$READY" == "yes" ]]; then
  kubectl -n default create secret generic "$PROBE" --from-literal=k=v >/dev/null 2>&1
fi
P=$(stored "default/$PROBE")
kubectl -n default delete secret "$PROBE" --ignore-not-found >/dev/null 2>&1
if [[ "$P" != "k8s:enc:aescbc:v1:key2" ]]; then
  echo "FAIL: a new secret is not stored in etcd with prefix k8s:enc:aescbc:v1:key2"
  exit 1
fi

if ! $ETCD get /registry/secrets/treasury/ --prefix -w json 2>/dev/null | python3 -c '
import sys, json, base64
kvs = json.load(sys.stdin).get("kvs") or []
seen = set()
for kv in kvs:
    name = base64.b64decode(kv["key"]).decode().rsplit("/", 1)[1]
    seen.add(name)
    assert base64.b64decode(kv["value"]).startswith(b"k8s:enc:aescbc:v1:key2:"), name
assert {"bank-api-key", "ledger-db", "signing-key"} <= seen
' >/dev/null 2>&1; then
  echo "FAIL: not all secrets in namespace treasury are stored in etcd with prefix k8s:enc:aescbc:v1:key2"
  exit 1
fi

if ! python3 - "$CONF" "$KEY1" <<'PY' >/dev/null 2>&1 || [[ "$(kubectl -n treasury-archive get secret ledger-2025 -o jsonpath='{.data.total}' 2>/dev/null | base64 -d 2>/dev/null)" != "1843920.55" ]]
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
r = [x for x in d["resources"] if "secrets" in x["resources"]][0]
assert sys.argv[2]
assert any(k["name"] == "key1" and k["secret"] == sys.argv[2]
           for p in r["providers"] if "aescbc" in p for k in p["aescbc"]["keys"])
PY
then
  echo "FAIL: key1 must stay in $CONF for reading, and data written with key1 (secret ledger-2025 in treasury-archive) must stay readable"
  exit 1
fi

echo "PASS: key2 is the write key, treasury secrets are rewritten with key2 and key1 data stays readable"
