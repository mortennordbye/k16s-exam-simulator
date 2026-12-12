#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

# Remove kube-apiserver flags (by prefix) and hostPath volumes (by path prefix)
# left over from an earlier attempt. Prints "changed" when the manifest changed.
strip_apiserver() {
  python3 - "$@" <<'PY'
import sys, yaml
M = "/etc/kubernetes/manifests/kube-apiserver.yaml"
flags = [a for a in sys.argv[1:] if a.startswith("--")]
paths = [a for a in sys.argv[1:] if a.startswith("/")]
d = yaml.safe_load(open(M))
c = d["spec"]["containers"][0]
before = yaml.safe_dump(d)
c["command"] = [x for x in c["command"] if not any(x.startswith(f) for f in flags)]
vols = d["spec"].get("volumes", [])
drop = {v["name"] for v in vols if any(v.get("hostPath", {}).get("path", "").startswith(p) for p in paths)}
d["spec"]["volumes"] = [v for v in vols if v["name"] not in drop]
c["volumeMounts"] = [m for m in c.get("volumeMounts", []) if m["name"] not in drop]
if yaml.safe_dump(d) != before:
    open(M, "w").write(yaml.safe_dump(d, default_flow_style=False, sort_keys=False))
    print("changed")
PY
}

# Wait until kubelet has started a new kube-apiserver process and it is ready.
wait_apiserver_restart() {
  local old="$1" new
  for _ in $(seq 1 100); do
    new=$(pgrep -xo kube-apiserver || true)
    if [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  echo "warning: kube-apiserver did not come back in time" >&2
  return 0
}

M=/etc/kubernetes/manifests/kube-apiserver.yaml
mkdir -p /etc/kubernetes/auth
rm -f /etc/kubernetes/auth/anonymous.yaml
OLD=$(pgrep -xo kube-apiserver || true)
CHANGED=no
[[ "$(strip_apiserver --anonymous-auth --authentication-config /etc/kubernetes/authn /etc/kubernetes/auth)" == "changed" ]] && CHANGED=yes
if grep -qE -- '--enable-admission-plugins=.*NodeRestriction' "$M"; then
  # drop NodeRestriction from the list; keep the flag with the other plugins
  sed -i -E '/--enable-admission-plugins=/{s/,NodeRestriction//; s/NodeRestriction,//; s/=NodeRestriction$/=NamespaceLifecycle/}' "$M"
  CHANGED=yes
fi
[[ "$CHANGED" == "yes" ]] && wait_apiserver_restart "$OLD"
echo "Environment ready: kube-apiserver accepts anonymous requests and runs without NodeRestriction"
