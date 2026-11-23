#!/usr/bin/env bash
set -eo pipefail

ROP=$(python3 -c "
import yaml
with open('/var/lib/kubelet/config.yaml') as f:
    cfg = yaml.safe_load(f)
print(cfg.get('readOnlyPort', 'missing'))
")
if [[ "$ROP" != "0" ]]; then
  echo "FAIL: readOnlyPort is not 0 (got: $ROP)"
  exit 1
fi

PKD=$(python3 -c "
import yaml
with open('/var/lib/kubelet/config.yaml') as f:
    cfg = yaml.safe_load(f)
print(cfg.get('protectKernelDefaults', 'missing'))
")
if [[ "$PKD" != "True" && "$PKD" != "true" ]]; then
  echo "FAIL: protectKernelDefaults is not true (got: $PKD)"
  exit 1
fi

if [[ ! -f /opt/cks3-cis/kubelet-readonlyport.txt ]]; then
  echo "FAIL: /opt/cks3-cis/kubelet-readonlyport.txt is missing"
  exit 1
fi

if ! grep -q 'readOnlyPort' /opt/cks3-cis/kubelet-readonlyport.txt; then
  echo "FAIL: kubelet-readonlyport.txt does not contain readOnlyPort"
  exit 1
fi

if [[ ! -f /opt/cks3-cis/kubelet-protect-kernel.txt ]]; then
  echo "FAIL: /opt/cks3-cis/kubelet-protect-kernel.txt is missing"
  exit 1
fi

if ! grep -q 'protectKernelDefaults' /opt/cks3-cis/kubelet-protect-kernel.txt; then
  echo "FAIL: kubelet-protect-kernel.txt does not contain protectKernelDefaults"
  exit 1
fi

# The running kubelet must use the new values, so the kubelet was restarted.
if ss -ltnH 2>/dev/null | awk '{print $4}' | grep -qE ':10255$'; then
  echo "FAIL: a process still listens on the kubelet read-only port 10255 (restart the kubelet)"
  exit 1
fi

LIVE_PKD=$(KUBECONFIG=/etc/kubernetes/admin.conf kubectl get --raw /api/v1/nodes/controlplane/proxy/configz 2>/dev/null | python3 -c "
import sys, json
c = json.load(sys.stdin).get('kubeletconfig', {})
print('ok' if c.get('protectKernelDefaults') is True and c.get('readOnlyPort', 0) == 0 else 'bad')
" 2>/dev/null)
if [[ "$LIVE_PKD" != "ok" ]]; then
  echo "FAIL: the running kubelet does not use protectKernelDefaults=true and readOnlyPort=0 (restart the kubelet)"
  exit 1
fi

if ! grep -qE 'readOnlyPort"?:[[:space:]]*0[[:space:]]*,?[[:space:]]*$' /opt/cks3-cis/kubelet-readonlyport.txt 2>/dev/null; then
  echo "FAIL: kubelet-readonlyport.txt does not contain the line readOnlyPort: 0"
  exit 1
fi

if ! grep -qE 'protectKernelDefaults"?:[[:space:]]*true' /opt/cks3-cis/kubelet-protect-kernel.txt 2>/dev/null; then
  echo "FAIL: kubelet-protect-kernel.txt does not contain the line protectKernelDefaults: true"
  exit 1
fi

echo "PASS: kubelet readOnlyPort=0 and protectKernelDefaults=true; both files saved"
