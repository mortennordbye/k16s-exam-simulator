#!/usr/bin/env bash
# Wrong answer for cks-real-2/14-falco-rule-output: changes the output in /etc/falco/falco_rules.yaml instead of falco_rules.local.yaml
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /etc/falco/config.d /var/log/falco
cat > /etc/falco/config.d/file-output.yaml <<'Y'
file_output:
  enabled: true
  keep_alive: false
  filename: /var/log/falco/alerts.log
Y
python3 - <<'PY'
import yaml
F = "/etc/falco/falco_rules.yaml"
d = yaml.safe_load(open(F))
for r in d:
    if isinstance(r, dict) and r.get("rule") == "Read sensitive file untrusted":
        r["output"] = "SENSITIVE-READ file=%fd.name user=%user.name pod=%k8s.pod.name ns=%k8s.ns.name"
open(F, "w").write(yaml.safe_dump(d, sort_keys=False, width=100000))
PY
systemctl restart falco
sleep 10
systemctl is-active falco
