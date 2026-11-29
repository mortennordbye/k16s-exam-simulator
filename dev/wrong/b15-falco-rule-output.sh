#!/usr/bin/env bash
# Wrong answer for cks-bank/b15-falco-rule-output: the rule output is changed in falco_rules.yaml, not in falco_rules.local.yaml
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /var/log/falco
cat > /etc/falco/config.d/k16s-file-output.yaml <<'YAML'
file_output:
  enabled: true
  keep_alive: false
  filename: /var/log/falco/alerts.log
YAML
python3 - <<'PY'
import yaml
F = "/etc/falco/falco_rules.yaml"
d = yaml.safe_load(open(F))
for x in d:
    if isinstance(x, dict) and x.get("rule") == "Read sensitive file untrusted":
        x["output"] = "SENSITIVE-READ file=%fd.name user=%user.name pod=%k8s.pod.name ns=%k8s.ns.name"
open(F, "w").write(yaml.safe_dump(d, sort_keys=False, width=100000))
PY
systemctl restart falco
sleep 8
systemctl is-active falco
