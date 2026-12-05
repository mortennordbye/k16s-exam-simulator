#!/usr/bin/env bash
# Start state: secrets are stored in etcd as plain text and
# /etc/kubernetes/enc/encryption.yaml does not exist.
# On a cluster without encryption this only creates the task data. When an
# earlier task (Mock 3 task 06, or a solved run of this task) left encryption on,
# the kube-apiserver gets a reset config with identity first and all old keys
# after it (old data stays readable, new writes are plain), all secrets are
# written again as plain text, and the old config file is removed. The flag then
# points at the reset file, so every check of this task fails until it is solved.
# At most one kube-apiserver restart.
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
M=/etc/kubernetes/manifests/kube-apiserver.yaml
C=/etc/kubernetes/enc/encryption.yaml
R=/etc/kubernetes/enc-reset/identity-first.yaml
START=$SECONDS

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

# 1. Encryption left from an earlier task: switch to identity first.
#    Prints RESET=yes when the manifest changed (kubelet restarts the apiserver).
mkdir -p "$(dirname "$R")"
RESET=no
OLD=$(pgrep -xo kube-apiserver || true)
if grep -q -- '--encryption-provider-config=' "$M"; then
  OUT=$(python3 - "$M" "$R" <<'PY'
import sys, os, yaml, json
M, R = sys.argv[1:3]
man = yaml.safe_load(open(M))
c = man["spec"]["containers"][0]
cur = [x.split("=", 1)[1] for x in c["command"] if x.startswith("--encryption-provider-config=")][-1]
if cur == R:
    print("RESET=no")
    sys.exit(0)
try:
    old = yaml.safe_load(open(cur)) or {}
except Exception:
    old = {}
res = []
for r in old.get("resources") or []:
    provs = [p for p in r.get("providers") or [] if "identity" not in p]
    res.append({"resources": r.get("resources") or [], "providers": [{"identity": {}}] + provs})
if not any("secrets" in r["resources"] for r in res):
    res.insert(0, {"resources": ["secrets"], "providers": [{"identity": {}}]})
new = json.loads(json.dumps({"apiVersion": "apiserver.config.k8s.io/v1",
                             "kind": "EncryptionConfiguration", "resources": res}))
open(R, "w").write(yaml.safe_dump(new, sort_keys=False))
os.chmod(R, 0o600)
c["command"] = [x for x in c["command"] if not x.startswith("--encryption-provider-config=")] + \
               ["--encryption-provider-config=" + R]
D = os.path.dirname(R)
mounts = c.setdefault("volumeMounts", [])
if not any(R.startswith(m["mountPath"].rstrip("/") + "/") for m in mounts):
    mounts.append({"name": "k16s-enc-reset", "mountPath": D, "readOnly": True})
    man["spec"].setdefault("volumes", []).append(
        {"name": "k16s-enc-reset", "hostPath": {"path": D, "type": "DirectoryOrCreate"}})
open(M, "w").write(yaml.safe_dump(man, default_flow_style=False, sort_keys=False))
print("RESET=yes")
PY
)
  eval "$OUT"
fi
if [[ "$RESET" == "yes" ]]; then
  echo "encryption at rest was left on by an earlier task: switching kube-apiserver to identity first"
  wait_apiserver_restart "$OLD"
fi

# The task asks the candidate to create this file: remove one left by an earlier task.
rm -f "$C"
mkdir -p /etc/kubernetes/enc

# 2. Write all secrets again, so they are stored as plain text (bounded in time).
if [[ "$RESET" == "yes" ]]; then
  if (( SECONDS - START < 90 )); then
    timeout 30 bash -c 'for _ in 1 2; do kubectl get secrets -A -o json | kubectl replace -f - >/dev/null 2>&1 && exit 0; done; exit 1' || \
      echo "warning: not all secrets were written again" >&2
  else
    echo "warning: no time left to write all secrets again" >&2
  fi
fi

# 3. Task data (written after the reset, so stored as plain text).
kubectl create namespace team-green --dry-run=client -o yaml | kubectl apply -f -
for s in db-creds api-token; do
  kubectl -n team-green delete secret "$s" --ignore-not-found >/dev/null
done
kubectl -n team-green create secret generic db-creds --from-literal=username=green --from-literal=password=Gr33nPassw0rd
kubectl -n team-green create secret generic api-token --from-literal=token=tok-7f3a9c21

# 4. An apiserver restart makes controller-manager and scheduler restart too: wait
#    for them (bounded, the server allows 120 s for a setup).
if [[ "$RESET" == "yes" ]]; then
  sleep 5
  while (( SECONDS - START < 110 )); do
    RD=$(kubectl -n kube-system get pods -l 'component in (kube-controller-manager,kube-scheduler)' \
         -o jsonpath='{range .items[*]}{.status.containerStatuses[0].ready}{" "}{end}' 2>/dev/null || true)
    [[ "$RD" == "true true " ]] && break
    sleep 3
  done
fi
echo "Environment ready: namespace team-green with secrets db-creds and api-token ($((SECONDS - START)) s)"
