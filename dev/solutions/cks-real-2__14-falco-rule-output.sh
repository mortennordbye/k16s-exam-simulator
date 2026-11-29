#!/usr/bin/env bash
# Reference solution for cks-real-2/14-falco-rule-output
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /etc/falco/config.d /var/log/falco
cat > /etc/falco/config.d/file-output.yaml <<'Y'
file_output:
  enabled: true
  keep_alive: false
  filename: /var/log/falco/alerts.log
Y
grep -q 'SENSITIVE-READ' /etc/falco/falco_rules.local.yaml 2>/dev/null || cat >> /etc/falco/falco_rules.local.yaml <<'Y'

- rule: Read sensitive file untrusted
  output: SENSITIVE-READ file=%fd.name user=%user.name pod=%k8s.pod.name ns=%k8s.ns.name
  override:
    output: replace
Y
systemctl restart falco
sleep 10
systemctl is-active falco
kubectl -n falco-lab exec probe -- cat /etc/shadow >/dev/null
sleep 3
tail -n 3 /var/log/falco/alerts.log
