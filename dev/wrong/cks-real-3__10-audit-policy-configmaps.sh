#!/usr/bin/env bash
# Wrong answer for cks-real-3/10-audit-policy-configmaps: writes "pods" instead of "pods/exec" (exec is
# not logged, pod get/list is) and the configmaps rule has no namespace (configmaps of every namespace are logged)
export KUBECONFIG=/etc/kubernetes/admin.conf

wait_api() { local old="$1"; for i in $(seq 1 180); do new=$(pgrep -xo kube-apiserver); [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1 && return 0; sleep 1; done; echo "apiserver not back"; }

mkdir -p /etc/kubernetes/logging /var/log/kube-audit
cat > /etc/kubernetes/logging/audit-policy.yaml <<'Y'
apiVersion: audit.k8s.io/v1
kind: Policy
omitStages:
- RequestReceived
rules:
- level: None
  resources:
  - group: ""
    resources: ["events"]
- level: Request
  resources:
  - group: ""
    resources: ["configmaps"]
- level: Metadata
  resources:
  - group: ""
    resources: ["pods"]
- level: None
Y
cp /etc/kubernetes/manifests/kube-apiserver.yaml /root/kube-apiserver.yaml.bak
OLD=$(pgrep -xo kube-apiserver)
python3 - <<'PY'
import yaml
M = "/etc/kubernetes/manifests/kube-apiserver.yaml"
d = yaml.safe_load(open(M)); c = d["spec"]["containers"][0]
c["command"] = [x for x in c["command"] if not x.startswith("--audit-")] + [
  "--audit-policy-file=/etc/kubernetes/logging/audit-policy.yaml",
  "--audit-log-path=/var/log/kube-audit/apiserver.log",
  "--audit-log-maxbackup=3", "--audit-log-maxage=7", "--audit-log-maxsize=50"]
names = {"audit-policy", "audit-log"}
c["volumeMounts"] = [m for m in c.get("volumeMounts", []) if m["name"] not in names] + [
  {"name": "audit-policy", "mountPath": "/etc/kubernetes/logging", "readOnly": True},
  {"name": "audit-log", "mountPath": "/var/log/kube-audit"}]
d["spec"]["volumes"] = [v for v in d["spec"].get("volumes", []) if v["name"] not in names] + [
  {"name": "audit-policy", "hostPath": {"path": "/etc/kubernetes/logging", "type": "DirectoryOrCreate"}},
  {"name": "audit-log", "hostPath": {"path": "/var/log/kube-audit", "type": "DirectoryOrCreate"}}]
open(M, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
wait_api "$OLD"
