#!/usr/bin/env bash
# Alternative valid answer for cks-real-1/05-cis-kubelet-auth: the config
# uses flow form (anonymous: {enabled: false}) and the saved file holds the
# two flow-form lines, not the grep -A2 block output.
export KUBECONFIG=/etc/kubernetes/admin.conf
C=/var/lib/kubelet/config.yaml

# wait_kubelet: kubelet healthy, node Ready, configz served
wait_kubelet() { sleep 5; for i in $(seq 1 120); do curl -sf http://127.0.0.1:10248/healthz >/dev/null && kubectl get node controlplane -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null | grep -q True && kubectl get --raw /api/v1/nodes/controlplane/proxy/configz >/dev/null 2>&1 && return 0; sleep 2; done; echo "kubelet not back"; }

cp $C /root/kubelet-config.yaml.bak
python3 - <<'PY'
import yaml
C = "/var/lib/kubelet/config.yaml"
d = yaml.safe_load(open(C))
d.setdefault("authentication", {}).setdefault("anonymous", {})["enabled"] = False
d.setdefault("authorization", {})["mode"] = "Webhook"
out = yaml.safe_dump(d, sort_keys=False)
# Write the anonymous block in flow form, as a person may type it.
out = out.replace("  anonymous:\n    enabled: false\n", "  anonymous: {enabled: false}\n")
open(C, "w").write(out)
PY
grep -q 'anonymous: {enabled: false}' $C || echo "note: flow form not written, config keeps the block form"
systemctl restart kubelet
wait_kubelet
mkdir -p /opt/cks3-cis
printf '  anonymous: {enabled: false}\n  mode: Webhook\n' > /opt/cks3-cis/kubelet-auth.txt
