#!/usr/bin/env bash
# Wrong answer for cks-real-1/05-cis-kubelet-auth: edits the config but does not restart the kubelet
export KUBECONFIG=/etc/kubernetes/admin.conf
C=/var/lib/kubelet/config.yaml
python3 - <<'PY'
import yaml
C = "/var/lib/kubelet/config.yaml"
d = yaml.safe_load(open(C))
d.setdefault("authentication", {}).setdefault("anonymous", {})["enabled"] = False
d.setdefault("authorization", {})["mode"] = "Webhook"
open(C, "w").write(yaml.safe_dump(d, sort_keys=False))
PY
mkdir -p /opt/cks3-cis
grep -A2 'authentication:\|authorization:' $C > /opt/cks3-cis/kubelet-auth.txt
