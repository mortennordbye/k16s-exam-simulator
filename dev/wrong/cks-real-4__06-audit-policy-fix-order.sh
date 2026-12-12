#!/usr/bin/env bash
# Wrong answer for cks-real-4/06-audit-policy-fix-order: flags and volumes right, but the
# catch-all "level: None" stays first (nothing is logged), no omitStages, no maxsize
export KUBECONFIG=/etc/kubernetes/admin.conf
wait_api() { local old="$1"; for i in $(seq 1 120); do new=$(pgrep -xo kube-apiserver); [[ -n "$new" && "$new" != "$old" ]] && kubectl get --raw=/readyz >/dev/null 2>&1 && return 0; sleep 1; done; echo "apiserver not back"; }
cat > /etc/kubernetes/auditing/policy.yaml <<'POL'
apiVersion: audit.k8s.io/v1
kind: Policy
rules:
- level: None
- level: Metadata
  resources:
  - group: ""
    resources: ["secrets"]
- level: Request
  resources:
  - group: ""
    resources: ["pods/exec"]
- level: RequestResponse
  namespaces: ["team-audit"]
  resources:
  - group: "apps"
    resources: ["deployments"]
POL
OLD=$(pgrep -xo kube-apiserver)
python3 - <<'PY'
import yaml
M = "/etc/kubernetes/manifests/kube-apiserver.yaml"
d = yaml.safe_load(open(M)); c = d["spec"]["containers"][0]
c["command"] = [x for x in c["command"] if not x.startswith("--audit-")] + [
  "--audit-policy-file=/etc/kubernetes/auditing/policy.yaml",
  "--audit-log-path=/var/log/k8s-audit/audit.log",
  "--audit-log-maxbackup=4", "--audit-log-maxage=5"]
c["volumeMounts"] = [m for m in c["volumeMounts"] if m["name"] not in ("audit-policy", "audit-log")] + [{"name": "audit-policy", "mountPath": "/etc/kubernetes/auditing", "readOnly": True},
                      {"name": "audit-log", "mountPath": "/var/log/k8s-audit"}]
d["spec"]["volumes"] = [v for v in d["spec"]["volumes"] if v["name"] not in ("audit-policy", "audit-log")] + [{"name": "audit-policy", "hostPath": {"path": "/etc/kubernetes/auditing", "type": "DirectoryOrCreate"}},
                         {"name": "audit-log", "hostPath": {"path": "/var/log/k8s-audit", "type": "DirectoryOrCreate"}}]
open(M, "w").write(yaml.safe_dump(d, default_flow_style=False, sort_keys=False))
PY
wait_api "$OLD"
