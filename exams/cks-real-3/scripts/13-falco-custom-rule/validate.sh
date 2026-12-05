#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
LOG=/var/log/falco/webshop-alerts.log
RULE="Package Manager In Webshop"
FMT='PKG-MGR proc=apk cmd=apk info -e musl pod=storefront ns=webshop'

if ! systemctl is-active -q falco; then
  echo "FAIL: the falco service is not running"
  exit 1
fi

# Start apk in the webshop pod and in a pod of another namespace, then read the new lines of the log.
BEFORE=$(wc -l < "$LOG" 2>/dev/null || echo 0)
for i in 1 2 3; do
  kubectl -n webshop exec storefront -- apk info -e musl >/dev/null 2>&1
  kubectl -n backoffice exec inventory -- apk info -e musl >/dev/null 2>&1
  sleep 2
done
NEW=""
for i in $(seq 1 8); do
  NEW=$(tail -n +"$((BEFORE + 1))" "$LOG" 2>/dev/null)
  [[ "$NEW" == *"$FMT"* ]] && break
  sleep 1
done
SHOP=$(echo "$NEW" | grep -F "$FMT")

if [[ -z "$SHOP" ]]; then
  echo "FAIL: running apk in pod webshop/storefront creates no line '$FMT' in $LOG"
  exit 1
fi

if ! echo "$SHOP" | grep -qiE 'critical PKG-MGR|"priority" *: *"critical"'; then
  echo "FAIL: the alert in $LOG does not have priority Critical"
  exit 1
fi

if [[ -z "$SHOP" ]] || echo "$NEW" | grep -qE 'PKG-MGR .*ns=backoffice'; then
  echo "FAIL: the rule must alert only for namespace webshop (no alert from webshop, or an alert from pod backoffice/inventory)"
  exit 1
fi

if ! python3 - "$RULE" <<'PY' >/dev/null 2>&1
import sys, yaml
docs = yaml.safe_load(open("/etc/falco/falco_rules.local.yaml")) or []
r = [x for x in docs if isinstance(x, dict) and x.get("rule") == sys.argv[1]]
assert r and r[-1].get("enabled", True) is not False and "PKG-MGR" in str(r[-1].get("output", ""))
PY
then
  echo "FAIL: /etc/falco/falco_rules.local.yaml has no rule named '$RULE' with the PKG-MGR output"
  exit 1
fi

ORIG=/var/lib/k16s/tasks/falco-etc.orig/falco_rules.yaml
if [[ -f "$ORIG" ]] && ! cmp -s "$ORIG" /etc/falco/falco_rules.yaml; then
  echo "FAIL: /etc/falco/falco_rules.yaml was changed: put the rule only in /etc/falco/falco_rules.local.yaml"
  exit 1
fi

echo "PASS: rule '$RULE' alerts with priority Critical in $LOG for package managers in namespace webshop"
