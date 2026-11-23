#!/usr/bin/env bash
# Wrong answer for cks-real-2/11-image-policy-webhook: skips TLS verification instead of trusting the backend CA
export KUBECONFIG=/etc/kubernetes/admin.conf

wait_api() { local old="$1"; for i in $(seq 1 180); do new=$(pgrep -xo kube-apiserver); [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1 && return 0; sleep 1; done; echo "apiserver not back"; }

P=/etc/kubernetes/policywebhook
cat > $P/admission_config.yaml <<'Y'
apiVersion: apiserver.config.k8s.io/v1
kind: AdmissionConfiguration
plugins:
- name: ImagePolicyWebhook
  configuration:
    imagePolicy:
      kubeConfigFile: /etc/kubernetes/policywebhook/kubeconf
      allowTTL: 30
      denyTTL: 30
      retryBackoff: 500
      defaultAllow: false
Y
cat > $P/kubeconf <<'Y'
apiVersion: v1
kind: Config
clusters:
- name: image-bouncer
  cluster:
    insecure-skip-tls-verify: true
    server: https://image-bouncer.k16s.local:8443/review
contexts:
- name: image-bouncer
  context:
    cluster: image-bouncer
    user: api-server
current-context: image-bouncer
users:
- name: api-server
  user: {}
Y
cp /etc/kubernetes/manifests/kube-apiserver.yaml /root/kube-apiserver.yaml.bak
OLD=$(pgrep -xo kube-apiserver)
python3 - <<'PY'
import yaml
M = "/etc/kubernetes/manifests/kube-apiserver.yaml"
d = yaml.safe_load(open(M)); c = d["spec"]["containers"][0]
cmd = []
for x in c["command"]:
    if x.startswith("--admission-control-config-file"):
        continue
    if x.startswith("--enable-admission-plugins=") and "ImagePolicyWebhook" not in x.split("=", 1)[1].split(","):
        x += ",ImagePolicyWebhook"
    cmd.append(x)
cmd.append("--admission-control-config-file=/etc/kubernetes/policywebhook/admission_config.yaml")
c["command"] = cmd
c["volumeMounts"] = [m for m in c.get("volumeMounts", []) if m["name"] != "policywebhook"] + [{"name": "policywebhook", "mountPath": "/etc/kubernetes/policywebhook", "readOnly": True}]
d["spec"]["volumes"] = [v for v in d["spec"].get("volumes", []) if v["name"] != "policywebhook"] + [{"name": "policywebhook", "hostPath": {"path": "/etc/kubernetes/policywebhook", "type": "DirectoryOrCreate"}}]
open(M, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
wait_api "$OLD"
kubectl -n team-red run test1 --image=nginx:latest --dry-run=server
kubectl -n team-red run test2 --image=nginx:1.27-alpine --dry-run=server
