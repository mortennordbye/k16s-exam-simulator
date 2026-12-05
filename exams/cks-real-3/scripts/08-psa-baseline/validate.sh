#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=telemetry
lbl() { kubectl get ns $NS -o jsonpath="{.metadata.labels.pod-security\.kubernetes\.io/$1}" 2>/dev/null; }

# Python helper: exit 1 when a pod spec breaks the baseline standard
# (host namespaces, privileged, hostPath, hostPort, added capabilities outside the baseline list).
BASELINE_PY='
def breaks_baseline(s):
    if s.get("hostNetwork") or s.get("hostPID") or s.get("hostIPC"):
        return True
    if any("hostPath" in v for v in s.get("volumes") or []):
        return True
    ok_caps = {"AUDIT_WRITE", "CHOWN", "DAC_OVERRIDE", "FOWNER", "FSETID", "KILL", "MKNOD", "NET_BIND_SERVICE",
               "SETFCAP", "SETGID", "SETPCAP", "SETUID", "SYS_CHROOT"}
    for c in (s.get("containers") or []) + (s.get("initContainers") or []) + (s.get("ephemeralContainers") or []):
        sc = c.get("securityContext") or {}
        if sc.get("privileged"):
            return True
        if not set((sc.get("capabilities") or {}).get("add") or []) <= ok_caps:
            return True
        if any(p.get("hostPort") for p in c.get("ports") or []):
            return True
    return False
'

if [[ "$(lbl enforce)" != "baseline" || "$(lbl enforce-version)" != "v1.37" ]]; then
  echo "FAIL: namespace telemetry does not enforce the baseline standard pinned to version v1.37"
  exit 1
fi

if [[ "$(lbl warn)" != "restricted" || "$(lbl audit)" != "restricted" || "$(lbl warn-version)" != "v1.37" || "$(lbl audit-version)" != "v1.37" ]]; then
  echo "FAIL: namespace telemetry does not warn and audit against the restricted standard pinned to version v1.37"
  exit 1
fi

D=$(kubectl -n $NS get deployment node-agent -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
if ! python3 -c "$BASELINE_PY"'
import sys, json
d = json.loads(sys.argv[1])
t = d["spec"]["template"]["spec"]
assert [c["image"] for c in t["containers"]] == ["busybox:1.37"]
assert not breaks_baseline(t)
' "$D" 2>/dev/null; then
  echo "FAIL: the pod template of deployment node-agent still breaks the baseline standard, or the image busybox:1.37 was changed"
  exit 1
fi

if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status", {})
assert d["spec"]["replicas"] == 2
assert s.get("observedGeneration") == d["metadata"]["generation"]
assert s.get("readyReplicas") == 2 and s.get("updatedReplicas") == 2 and s.get("replicas") == 2
' "$D" 2>/dev/null; then
  echo "FAIL: deployment node-agent does not have 2 ready, up-to-date replicas"
  exit 1
fi

P=$(kubectl -n $NS get pods -o json 2>/dev/null)
[[ -n "$P" ]] || P='{"items":[{"metadata":{"name":"debug-shell"},"spec":{"hostPID":true}}]}'
if ! python3 -c "$BASELINE_PY"'
import sys, json
for p in json.loads(sys.argv[1])["items"]:
    if p["metadata"].get("deletionTimestamp"):
        continue
    assert p["metadata"]["name"] != "debug-shell"
    assert not breaks_baseline(p["spec"])
' "$P" 2>/dev/null; then
  echo "FAIL: pods that break the baseline standard still run in namespace telemetry (bare pod or old node-agent pods)"
  exit 1
fi

if [[ "$(kubectl -n $NS get pod log-shipper -o jsonpath='{.spec.containers[0].image}' 2>/dev/null)" != "busybox:1.37" ]]; then
  echo "FAIL: pod log-shipper is allowed by the baseline standard and must not be deleted"
  exit 1
fi

echo "PASS: telemetry enforces baseline, warns and audits restricted, and runs only baseline pods"
