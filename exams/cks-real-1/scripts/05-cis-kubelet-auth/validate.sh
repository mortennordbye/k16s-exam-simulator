#!/usr/bin/env bash
set -eo pipefail

ANON=$(python3 -c "
import yaml
with open('/var/lib/kubelet/config.yaml') as f:
    cfg = yaml.safe_load(f)
print(cfg.get('authentication',{}).get('anonymous',{}).get('enabled', 'missing'))
")
if [[ "$ANON" != "False" && "$ANON" != "false" ]]; then
  echo "FAIL: authentication.anonymous.enabled is not false (got: $ANON)"
  exit 1
fi

MODE=$(python3 -c "
import yaml
with open('/var/lib/kubelet/config.yaml') as f:
    cfg = yaml.safe_load(f)
print(cfg.get('authorization',{}).get('mode', 'missing'))
")
if [[ "$MODE" != "Webhook" ]]; then
  echo "FAIL: authorization.mode is not Webhook (got: $MODE)"
  exit 1
fi

if [[ ! -f /opt/cks3-cis/kubelet-auth.txt ]]; then
  echo "FAIL: /opt/cks3-cis/kubelet-auth.txt is missing"
  exit 1
fi

if ! grep -q 'enabled\|anonymous' /opt/cks3-cis/kubelet-auth.txt || \
   ! grep -q 'mode\|authorization' /opt/cks3-cis/kubelet-auth.txt; then
  echo "FAIL: kubelet-auth.txt must contain both the anonymous and mode lines"
  exit 1
fi

# The running kubelet (configz) must use the new values, so the kubelet was restarted.
LIVE_AUTH=$(KUBECONFIG=/etc/kubernetes/admin.conf kubectl get --raw /api/v1/nodes/controlplane/proxy/configz 2>/dev/null | python3 -c "
import sys, json
c = json.load(sys.stdin).get('kubeletconfig', {})
anon = c.get('authentication', {}).get('anonymous', {}).get('enabled')
mode = c.get('authorization', {}).get('mode')
print('ok' if anon is False and mode == 'Webhook' else 'bad')
" 2>/dev/null)
if [[ "$LIVE_AUTH" != "ok" ]]; then
  echo "FAIL: the running kubelet does not use anonymous.enabled=false and mode=Webhook (restart the kubelet)"
  exit 1
fi

if ! grep -qE 'enabled"?:[[:space:]]*false' /opt/cks3-cis/kubelet-auth.txt 2>/dev/null; then
  echo "FAIL: kubelet-auth.txt does not contain the line enabled: false (anonymous)"
  exit 1
fi

if ! grep -qE 'mode"?:[[:space:]]*"?Webhook' /opt/cks3-cis/kubelet-auth.txt 2>/dev/null; then
  echo "FAIL: kubelet-auth.txt does not contain the line mode: Webhook"
  exit 1
fi

echo "PASS: kubelet anonymous auth disabled, authorization mode=Webhook; file saved"
