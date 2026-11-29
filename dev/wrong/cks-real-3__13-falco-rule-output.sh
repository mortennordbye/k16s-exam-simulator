#!/usr/bin/env bash
# Wrong answer for cks-real-3/13-falco-rule-output: overrides the rule output but does not turn on file_output, so alerts.log stays empty
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /var/log/falco
grep -q 'SENSITIVE-READ' /etc/falco/falco_rules.local.yaml 2>/dev/null || cat >> /etc/falco/falco_rules.local.yaml <<'Y'

- rule: Read sensitive file untrusted
  output: SENSITIVE-READ file=%fd.name user=%user.name pod=%k8s.pod.name ns=%k8s.ns.name
  override:
    output: replace
Y
systemctl restart falco
sleep 10
systemctl is-active falco
