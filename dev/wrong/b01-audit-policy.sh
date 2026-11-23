#!/usr/bin/env bash
# Wrong answer for cks-bank/b01-audit-policy: the secrets rule has no namespaces filter, so secrets in all namespaces are logged
export KUBECONFIG=/etc/kubernetes/admin.conf

wait_api() { local old="$1"; for i in $(seq 1 120); do new=$(pgrep -xo kube-apiserver); [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1 && return 0; sleep 1; done; echo "apiserver not back"; }

cat > /etc/kubernetes/audit/policy.yaml <<'YAML'
apiVersion: audit.k8s.io/v1
kind: Policy
omitStages:
- RequestReceived
rules:
- level: Metadata
  resources:
  - group: ""
    resources: ["secrets"]
- level: RequestResponse
  verbs: ["create", "update", "patch", "delete"]
  resources:
  - group: ""
    resources: ["pods"]
- level: Request
  namespaces: ["prod-secure"]
  resources:
  - group: "apps"
    resources: ["deployments"]
- level: None
YAML
OLD=$(pgrep -xo kube-apiserver)
python3 - <<'PY'
import yaml
M = "/etc/kubernetes/manifests/kube-apiserver.yaml"
d = yaml.safe_load(open(M)); c = d["spec"]["containers"][0]
c["command"] = [x for x in c["command"] if not x.startswith("--audit-")] + [
  "--audit-policy-file=/etc/kubernetes/audit/policy.yaml",
  "--audit-log-path=/var/log/kubernetes/audit/audit.log",
  "--audit-log-maxbackup=2", "--audit-log-maxage=10"]
names = {"audit-policy", "audit-log"}
c["volumeMounts"] = [m for m in c["volumeMounts"] if m["name"] not in names] + [
  {"name": "audit-policy", "mountPath": "/etc/kubernetes/audit", "readOnly": True},
  {"name": "audit-log", "mountPath": "/var/log/kubernetes/audit"}]
d["spec"]["volumes"] = [v for v in d["spec"]["volumes"] if v["name"] not in names] + [
  {"name": "audit-policy", "hostPath": {"path": "/etc/kubernetes/audit", "type": "DirectoryOrCreate"}},
  {"name": "audit-log", "hostPath": {"path": "/var/log/kubernetes/audit", "type": "DirectoryOrCreate"}}]
open(M, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
wait_api "$OLD"
