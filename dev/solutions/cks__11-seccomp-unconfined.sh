#!/usr/bin/env bash
# Reference solution for cks/11-seccomp-unconfined
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-seccomp
kubectl get pod unconfined-pod -n seccomp-fix -o yaml > /opt/cks-seccomp/fixed-pod.yaml
python3 - <<'PY'
import yaml
F = "/opt/cks-seccomp/fixed-pod.yaml"
d = yaml.safe_load(open(F))
d.pop("status", None)
for k in ("uid", "resourceVersion", "creationTimestamp", "managedFields"):
    d["metadata"].pop(k, None)
d["spec"].setdefault("securityContext", {})["seccompProfile"] = {"type": "RuntimeDefault"}
open(F, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
kubectl replace --force -f /opt/cks-seccomp/fixed-pod.yaml
kubectl wait --for=condition=Ready pod/unconfined-pod -n seccomp-fix --timeout=120s
