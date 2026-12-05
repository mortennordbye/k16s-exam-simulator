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

# The saved lines may use any YAML form: block (anonymous: / enabled: false),
# flow (anonymous: {enabled: false}), quoted values, a copy of the whole file
# or a grep -A fragment. Prints "anon" and/or "mode" for each setting found.
read -r -d '' SAVED_PY <<'EOF' || true
import re, sys
KEY = r"""\s*["']?([\w.-]+)["']?\s*:"""
try:
    import yaml
    def load(s):
        try:
            return yaml.safe_load(s)
        except Exception:
            return None
except ImportError:
    def load(s):
        m = re.fullmatch(KEY + r"\s*(.*?)\s*", s)
        if not m:
            return None
        k, v = m.group(1), m.group(2)
        f = re.fullmatch(r"""\{\s*["']?enabled["']?\s*:\s*["']?(\w+)["']?\s*\}""", v)
        if f:
            return {k: {"enabled": False if f.group(1).lower() == "false" else f.group(1)}}
        v = v.strip("\"'")
        return {k: False if v.lower() == "false" else v}
text = open(sys.argv[1]).read()
lines = text.splitlines()
found = set()
def walk(o, parent):
    if not isinstance(o, dict):
        return
    for k, v in o.items():
        if k == "anonymous" and isinstance(v, dict) and v.get("enabled") is False:
            found.add("anon")
        if k == "enabled" and v is False and parent in (None, "anonymous"):
            found.add("anon")
        if k == "mode" and v == "Webhook" and parent in (None, "authorization"):
            found.add("mode")
        walk(v, k)
# The whole file (a full config or a valid YAML part) ...
walk(load(text), None)
# ... and each line alone, with the key of the nearest less indented line above as parent.
def ind(l):
    return len(l) - len(l.lstrip())
def skip(t):
    return not t or t.startswith("#") or t in ("--", "---")
for i, l in enumerate(lines):
    if skip(l.strip()):
        continue
    parent = None
    for p in reversed(lines[:i]):
        if not skip(p.strip()) and ind(p) < ind(l):
            m = re.match(KEY, p)
            parent = m.group(1) if m else None
            break
    walk(load(l.strip()), parent)
print(" ".join(sorted(found)))
EOF
SAVED=$(python3 -c "$SAVED_PY" /opt/cks3-cis/kubelet-auth.txt 2>/dev/null)

if [[ " $SAVED " != *" anon "* ]]; then
  echo "FAIL: kubelet-auth.txt does not contain the line enabled: false (anonymous)"
  exit 1
fi

if [[ " $SAVED " != *" mode "* ]]; then
  echo "FAIL: kubelet-auth.txt does not contain the line mode: Webhook"
  exit 1
fi

echo "PASS: kubelet anonymous auth disabled, authorization mode=Webhook; file saved"
