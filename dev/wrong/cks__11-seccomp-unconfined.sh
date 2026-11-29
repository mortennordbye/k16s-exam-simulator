#!/usr/bin/env bash
# Wrong answer for cks/11-seccomp-unconfined: pod recreated from an edited temp copy, saved file is still the Unconfined export
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-seccomp
kubectl get pod unconfined-pod -n seccomp-fix -o yaml > /opt/cks-seccomp/fixed-pod.yaml
python3 - <<'PY'
import yaml
d = yaml.safe_load(open("/opt/cks-seccomp/fixed-pod.yaml"))
d.pop("status", None)
for k in ("uid", "resourceVersion", "creationTimestamp", "managedFields"):
    d["metadata"].pop(k, None)
d["spec"].setdefault("securityContext", {})["seccompProfile"] = {"type": "RuntimeDefault"}
open("/tmp/fixed-pod.yaml", "w").write(yaml.safe_dump(d, sort_keys=False))
PY
kubectl replace --force -f /tmp/fixed-pod.yaml
kubectl wait --for=condition=Ready pod/unconfined-pod -n seccomp-fix --timeout=120s
