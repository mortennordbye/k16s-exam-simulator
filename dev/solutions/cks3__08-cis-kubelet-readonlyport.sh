#!/usr/bin/env bash
# Reference solution for cks3/08-cis-kubelet-readonlyport
export KUBECONFIG=/etc/kubernetes/admin.conf
C=/var/lib/kubelet/config.yaml

wait_kubelet() { sleep 5; for i in $(seq 1 120); do curl -sf http://127.0.0.1:10248/healthz >/dev/null && kubectl get node controlplane -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null | grep -q True && kubectl get --raw /api/v1/nodes/controlplane/proxy/configz >/dev/null 2>&1 && return 0; sleep 2; done; echo "kubelet not back"; }

cp $C /root/kubelet-config.yaml.bak
# protectKernelDefaults needs these kernel settings, or the kubelet does not start
cat > /etc/sysctl.d/90-kubelet.conf <<'EOF'
vm.overcommit_memory=1
vm.panic_on_oom=0
kernel.panic=10
kernel.panic_on_oops=1
EOF
sysctl --system >/dev/null
python3 - <<'PY'
import yaml
C = "/var/lib/kubelet/config.yaml"
d = yaml.safe_load(open(C))
d["readOnlyPort"] = 0
d["protectKernelDefaults"] = True
open(C, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
systemctl restart kubelet
wait_kubelet
mkdir -p /opt/cks3-cis
grep 'readOnlyPort' $C > /opt/cks3-cis/kubelet-readonlyport.txt
grep 'protectKernelDefaults' $C > /opt/cks3-cis/kubelet-protect-kernel.txt
