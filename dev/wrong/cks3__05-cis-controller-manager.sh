#!/usr/bin/env bash
# Wrong answer for cks3/05-cis-controller-manager: skips the "Also check" part, no controller-manager-sa-creds.txt
export KUBECONFIG=/etc/kubernetes/admin.conf
M=/etc/kubernetes/manifests/kube-controller-manager.yaml

wait_kcm() { for i in $(seq 1 180); do pgrep -f -- "^kube-controller-manager (.* )?--profiling=false( |$)" >/dev/null && [[ "$(curl -sk https://127.0.0.1:10257/healthz)" == ok ]] && return 0; sleep 1; done; echo "controller-manager not back"; }

python3 - $M --profiling=false <<'PY'
import sys, yaml
m, *flags = sys.argv[1:]
d = yaml.safe_load(open(m)); c = d["spec"]["containers"][0]
names = [f.split("=")[0] for f in flags]
c["command"] = [x for x in c["command"] if x.split("=")[0] not in names] + flags
open(m, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
wait_kcm
mkdir -p /opt/cks3-cis
grep 'profiling' $M > /opt/cks3-cis/controller-manager-profiling.txt
rm -f /opt/cks3-cis/controller-manager-sa-creds.txt
