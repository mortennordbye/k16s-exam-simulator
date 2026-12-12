#!/usr/bin/env bash
# Start state: kube-controller-manager without --use-service-account-credentials and with
# --bind-address=0.0.0.0, kube-scheduler with --bind-address=0.0.0.0 (1.3.3, 1.3.7, 1.4.2 FAIL).
# The lab's kubeadm config sets bind-address 0.0.0.0, so its probes have no host. The setup
# adds host 127.0.0.1 to the probes, as a default kubeadm manifest has it.
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/course/kube-bench
rm -f /opt/course/kube-bench/master.txt
CM=/etc/kubernetes/manifests/kube-controller-manager.yaml
SC=/etc/kubernetes/manifests/kube-scheduler.yaml
python3 - "$CM" "$SC" <<'PY'
import sys, yaml
def edit(path, drop, add):
    d = yaml.safe_load(open(path)); c = d["spec"]["containers"][0]
    before = yaml.safe_dump(d)
    c["command"] = [x for x in c["command"] if not any(x.startswith(f) for f in drop)] + add
    # Probes on 127.0.0.1, as in a default kubeadm manifest: they then work with both
    # bind addresses (without a host they go to the node IP).
    for pr in ("livenessProbe", "startupProbe", "readinessProbe"):
        if pr in c and "httpGet" in c[pr]:
            c[pr]["httpGet"]["host"] = "127.0.0.1"
    if yaml.safe_dump(d) != before:
        open(path, "w").write(yaml.safe_dump(d, default_flow_style=False, sort_keys=False))
edit(sys.argv[1], ["--use-service-account-credentials", "--bind-address"], ["--bind-address=0.0.0.0"])
edit(sys.argv[2], ["--bind-address"], ["--bind-address=0.0.0.0"])
PY
# Wait until both components run with the new arguments and are Ready again (bounded).
args() { ps -ewwo args | grep -E "^$1 " | head -1 || true; }
# Bounded to stay well under the 120 s setup limit; the task works without this wait.
for _ in $(seq 1 75); do
  a=$(args kube-controller-manager); b=$(args kube-scheduler)
  if [[ "$a" == *"--bind-address=0.0.0.0"* && "$a" != *"--use-service-account-credentials"* && "$b" == *"--bind-address=0.0.0.0"* ]]; then
    R1=$(kubectl -n kube-system get pod kube-controller-manager-controlplane -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || true)
    R2=$(kubectl -n kube-system get pod kube-scheduler-controlplane -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || true)
    [[ "$R1" == "True" && "$R2" == "True" ]] && break
  fi
  sleep 1
done
echo "Environment ready: run kube-bench for master and fix 1.3.3, 1.3.7 and 1.4.2"
