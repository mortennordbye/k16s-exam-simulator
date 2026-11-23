#!/usr/bin/env bash
# Wrong answer for cks3/08-cis-kubelet-readonlyport: edits the config but does not restart the kubelet, port 10255 stays open
export KUBECONFIG=/etc/kubernetes/admin.conf
C=/var/lib/kubelet/config.yaml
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
mkdir -p /opt/cks3-cis
grep 'readOnlyPort' $C > /opt/cks3-cis/kubelet-readonlyport.txt
grep 'protectKernelDefaults' $C > /opt/cks3-cis/kubelet-protect-kernel.txt
