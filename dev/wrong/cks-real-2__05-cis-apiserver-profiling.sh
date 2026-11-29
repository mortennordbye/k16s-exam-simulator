#!/usr/bin/env bash
# Wrong answer for cks-real-2/05-cis-apiserver-profiling: adds --profiling=false to the kube-controller-manager manifest instead of kube-apiserver
export KUBECONFIG=/etc/kubernetes/admin.conf
OLD=$(pgrep -xo kube-controller-manager)
python3 - <<'PY'
import yaml
M = "/etc/kubernetes/manifests/kube-controller-manager.yaml"
d = yaml.safe_load(open(M)); c = d["spec"]["containers"][0]
if "--profiling=false" not in c["command"]:
    c["command"] = [x for x in c["command"] if not x.startswith("--profiling")] + ["--profiling=false"]
    open(M, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
for i in $(seq 1 90); do NEW=$(pgrep -xo kube-controller-manager); [[ -n "$NEW" && "$NEW" != "$OLD" ]] && break; sleep 1; done
kubectl -n kube-system wait --for=condition=Ready pod/kube-controller-manager-controlplane --timeout=120s
