#!/usr/bin/env bash
# Reference solution for cks-real-3/13-falco-custom-rule
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /etc/falco/config.d /var/log/falco
cat > /etc/falco/config.d/file-output.yaml <<'Y'
file_output:
  enabled: true
  keep_alive: false
  filename: /var/log/falco/webshop-alerts.log
Y
grep -q 'Package Manager In Webshop' /etc/falco/falco_rules.local.yaml 2>/dev/null || cat >> /etc/falco/falco_rules.local.yaml <<'Y'

- rule: Package Manager In Webshop
  desc: A package manager is started in a container in namespace webshop
  condition: >
    spawned_process and container
    and k8s.ns.name = "webshop"
    and proc.name in (apk, apt, apt-get, dpkg)
  output: PKG-MGR proc=%proc.name cmd=%proc.cmdline pod=%k8s.pod.name ns=%k8s.ns.name
  priority: CRITICAL
Y
systemctl restart falco
sleep 10
systemctl is-active falco
kubectl -n webshop exec storefront -- apk info -e musl >/dev/null
kubectl -n backoffice exec inventory -- apk info -e musl >/dev/null
sleep 3
tail -n 3 /var/log/falco/webshop-alerts.log
