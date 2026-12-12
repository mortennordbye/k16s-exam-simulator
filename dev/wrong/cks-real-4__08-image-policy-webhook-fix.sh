#!/usr/bin/env bash
# Wrong answer for cks-real-4/08-image-policy-webhook-fix: kubeconfig fixed and plugin enabled,
# but defaultAllow stays true (pods are allowed when the backend cannot be reached)
export KUBECONFIG=/etc/kubernetes/admin.conf
wait_api() { local old="$1"; for i in $(seq 1 120); do new=$(pgrep -xo kube-apiserver); [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1 && return 0; sleep 1; done; echo "apiserver not back"; }
P=/etc/kubernetes/imgpolicy
sed -i -e 's#:9443/review#:8443/review#' -e 's#/etc/kubernetes/imgpolicy/webhook-ca.pem#/etc/kubernetes/imgpolicy/ca.crt#' $P/webhook.kubeconfig
OLD=$(pgrep -xo kube-apiserver)
python3 - <<'PY'
import yaml
M = "/etc/kubernetes/manifests/kube-apiserver.yaml"
d = yaml.safe_load(open(M)); c = d["spec"]["containers"][0]
cmd = []
for x in c["command"]:
    if x.startswith("--enable-admission-plugins=") and "ImagePolicyWebhook" not in x:
        x = x + ",ImagePolicyWebhook"
    if not x.startswith("--admission-control-config-file="):
        cmd.append(x)
cmd.append("--admission-control-config-file=/etc/kubernetes/imgpolicy/admission.yaml")
c["command"] = cmd
c["volumeMounts"] = [m for m in c["volumeMounts"] if m["name"] != "imgpolicy"] + [{"name": "imgpolicy", "mountPath": "/etc/kubernetes/imgpolicy", "readOnly": True}]
d["spec"]["volumes"] = [v for v in d["spec"]["volumes"] if v["name"] != "imgpolicy"] + [{"name": "imgpolicy", "hostPath": {"path": "/etc/kubernetes/imgpolicy", "type": "DirectoryOrCreate"}}]
open(M, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
wait_api "$OLD"
kubectl -n img-secure run t1 --image=nginx:latest --dry-run=server -o name || true
