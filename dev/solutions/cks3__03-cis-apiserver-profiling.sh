#!/usr/bin/env bash
# Reference solution for cks3/03-cis-apiserver-profiling
export KUBECONFIG=/etc/kubernetes/admin.conf
M=/etc/kubernetes/manifests/kube-apiserver.yaml

# wait_flag BINARY FLAG: the running process has FLAG and the apiserver is ready
wait_flag() { for i in $(seq 1 180); do pgrep -f -- "^$1 (.* )?$2( |$)" >/dev/null && kubectl get --raw=/readyz >/dev/null 2>&1 && return 0; sleep 1; done; echo "$1 not back with $2"; }

cp $M /root/kube-apiserver.yaml.bak
python3 - $M --profiling=false <<'PY'
import sys, yaml
m, *flags = sys.argv[1:]
d = yaml.safe_load(open(m)); c = d["spec"]["containers"][0]
names = [f.split("=")[0] for f in flags]
c["command"] = [x for x in c["command"] if x.split("=")[0] not in names] + flags
open(m, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
wait_flag kube-apiserver --profiling=false
mkdir -p /opt/cks3-cis
grep 'profiling' $M > /opt/cks3-cis/apiserver-profiling.txt
