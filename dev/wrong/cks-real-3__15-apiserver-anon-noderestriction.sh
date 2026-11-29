#!/usr/bin/env bash
# Wrong answer for cks-real-3/15-apiserver-anon-noderestriction: configures anonymous auth but does not add NodeRestriction to the admission plugins
export KUBECONFIG=/etc/kubernetes/admin.conf

wait_api() { local old="$1"; for i in $(seq 1 180); do new=$(pgrep -xo kube-apiserver); [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1 && return 0; sleep 1; done; echo "apiserver not back"; }

mkdir -p /etc/kubernetes/authn
cat > /etc/kubernetes/authn/authn-config.yaml <<'Y'
apiVersion: apiserver.config.k8s.io/v1
kind: AuthenticationConfiguration
anonymous:
  enabled: true
  conditions:
  - path: /livez
  - path: /readyz
  - path: /healthz
Y
cp /etc/kubernetes/manifests/kube-apiserver.yaml /root/kube-apiserver.yaml.bak
OLD=$(pgrep -xo kube-apiserver)
python3 - <<'PY'
import yaml
M = "/etc/kubernetes/manifests/kube-apiserver.yaml"
d = yaml.safe_load(open(M)); c = d["spec"]["containers"][0]
cmd = []
for x in c["command"]:
    if x.startswith("--anonymous-auth") or x.startswith("--authentication-config"):
        continue
    if False and x.startswith("--enable-admission-plugins=") and "NodeRestriction" not in x.split("=", 1)[1].split(","):
        x += ",NodeRestriction"
    cmd.append(x)
cmd.append("--authentication-config=/etc/kubernetes/authn/authn-config.yaml")
c["command"] = cmd
c["volumeMounts"] = [m for m in c.get("volumeMounts", []) if m["name"] != "authn"] + [{"name": "authn", "mountPath": "/etc/kubernetes/authn", "readOnly": True}]
d["spec"]["volumes"] = [v for v in d["spec"].get("volumes", []) if v["name"] != "authn"] + [{"name": "authn", "hostPath": {"path": "/etc/kubernetes/authn", "type": "DirectoryOrCreate"}}]
open(M, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
wait_api "$OLD"
IP=$(ps -eo args | grep -E '^kube-apiserver ' | tr ' ' '\n' | grep -- '--advertise-address=' | cut -d= -f2)
curl -sk https://${IP:-127.0.0.1}:6443/version; echo
curl -sk https://${IP:-127.0.0.1}:6443/livez; echo
