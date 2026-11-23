#!/usr/bin/env bash
# Wrong answer for cks-real-1/02-cis-kube-bench-master: fixes 1.3.2 (controller-manager) but forgets 1.4.1 (scheduler)
export KUBECONFIG=/etc/kubernetes/admin.conf
kube-bench run --targets master 2>/dev/null > /opt/cks3-cis/kube-bench-master.txt
OLD=$(pgrep -xo kube-controller-manager)
python3 - <<'PY'
import yaml
M = "/etc/kubernetes/manifests/kube-controller-manager.yaml"
d = yaml.safe_load(open(M)); c = d["spec"]["containers"][0]
c["command"] = [x for x in c["command"] if not x.startswith("--profiling")] + ["--profiling=false"]
open(M, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
for i in $(seq 1 120); do NEW=$(pgrep -xo kube-controller-manager); [[ -n "$NEW" && "$NEW" != "$OLD" ]] && break; sleep 1; done
sleep 5
kubectl -n kube-system wait --for=condition=Ready pod/kube-controller-manager-controlplane --timeout=180s
