#!/usr/bin/env bash
# Reference solution for cks3/05-cis-controller-manager
export KUBECONFIG=/etc/kubernetes/admin.conf
M=/etc/kubernetes/manifests/kube-controller-manager.yaml

# wait_kcm: the running controller-manager has --profiling=false and is healthy
wait_kcm() { for i in $(seq 1 180); do pgrep -f -- "^kube-controller-manager (.* )?--profiling=false( |$)" >/dev/null && [[ "$(curl -sk https://127.0.0.1:10257/healthz)" == ok ]] && return 0; sleep 1; done; echo "controller-manager not back"; }

cp $M /root/kube-controller-manager.yaml.bak
python3 - $M --profiling=false <<'PY'
import sys, yaml
m, *flags = sys.argv[1:]
d = yaml.safe_load(open(m)); c = d["spec"]["containers"][0]
names = [f.split("=")[0] for f in flags]
c["command"] = [x for x in c["command"] if x.split("=")[0] not in names] + flags
if not any(x.startswith("--use-service-account-credentials") for x in c["command"]):
    c["command"].append("--use-service-account-credentials=true")
open(m, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
wait_kcm
mkdir -p /opt/cks3-cis
grep 'profiling' $M > /opt/cks3-cis/controller-manager-profiling.txt
grep 'service-account-credentials' $M > /opt/cks3-cis/controller-manager-sa-creds.txt
