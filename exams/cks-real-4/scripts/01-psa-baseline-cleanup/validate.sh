#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=payments
lbl() { kubectl get ns $NS -o jsonpath="{.metadata.labels.pod-security\.kubernetes\.io/$1}" 2>/dev/null; }

# Python check: does a pod spec break the baseline standard? Prints nothing when it is allowed.
BASELINE_PY='
import sys, json
ALLOWED = {"AUDIT_WRITE","CHOWN","DAC_OVERRIDE","FOWNER","FSETID","KILL","MKNOD","NET_BIND_SERVICE",
           "SETFCAP","SETGID","SETPCAP","SETUID","SYS_CHROOT"}
def bad(s):
    if s.get("hostPID") or s.get("hostIPC") or s.get("hostNetwork"):
        return "host namespaces"
    for v in s.get("volumes") or []:
        if "hostPath" in v:
            return "hostPath"
    for c in (s.get("containers") or []) + (s.get("initContainers") or []):
        sc = c.get("securityContext") or {}
        if sc.get("privileged"):
            return "privileged"
        if set(((sc.get("capabilities") or {}).get("add")) or []) - ALLOWED:
            return "capabilities"
        for p in c.get("ports") or []:
            if p.get("hostPort"):
                return "hostPort"
    return ""
'

if [[ "$(lbl enforce)" != "baseline" ]]; then
  echo "FAIL: namespace payments does not enforce the baseline standard"
  exit 1
fi

if [[ "$(lbl warn)" != "restricted" || "$(lbl audit)" != "restricted" ]]; then
  echo "FAIL: namespace payments must warn and audit about violations of the restricted standard"
  exit 1
fi

D=$(kubectl -n $NS get deployment checkout -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
if ! python3 -c "$BASELINE_PY"'
d = json.loads(sys.argv[1]); s = d.get("status", {}); t = d["spec"]["template"]["spec"]
assert t["containers"][0]["image"] == "nginxinc/nginx-unprivileged:1.27-alpine"
assert s.get("readyReplicas") == 2 and s.get("updatedReplicas") == 2 and s.get("replicas") == 2
assert bad(t) == ""
' "$D" 2>/dev/null; then
  echo "FAIL: deployment checkout must run 2 ready, up-to-date replicas with the original image and a pod template that baseline allows"
  exit 1
fi

P=$(kubectl -n $NS get pods -o json 2>/dev/null)
[[ -n "$P" ]] || P='{"items":[{"spec":{"hostPID":true}}]}'
if ! python3 -c "$BASELINE_PY"'
for p in json.loads(sys.argv[1])["items"]:
    if (p.get("metadata") or {}).get("deletionTimestamp"):
        continue
    assert bad(p["spec"]) == ""
' "$P" 2>/dev/null; then
  echo "FAIL: pods that break the baseline standard still exist in namespace payments"
  exit 1
fi

echo "PASS: payments enforces baseline, warns and audits restricted, and runs no pod that breaks baseline"
