#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf

APISERVER_ARGS=$(ps -ewwo args | grep -E '^kube-apiserver ' | head -1 | tr ' ' '\n')
api_arg() { echo "$APISERVER_ARGS" | grep -E "^--$1=" | tail -1 | cut -d= -f2-; }

ACF=/etc/kubernetes/imgpolicy/admission.yaml
READY=no
kubectl get --raw=/readyz >/dev/null 2>&1 && READY=yes

if [[ "$READY" != "yes" ]] || ! api_arg enable-admission-plugins | tr ',' '\n' | grep -qx ImagePolicyWebhook; then
  echo "FAIL: kube-apiserver is not ready or ImagePolicyWebhook is not in --enable-admission-plugins"
  exit 1
fi

# NodeRestriction is not checked here: task 09 (run after this one) asks for it.
if [[ "$(api_arg admission-control-config-file)" != "$ACF" ]]; then
  echo "FAIL: kube-apiserver must use --admission-control-config-file=$ACF"
  exit 1
fi

KUBECONF=$(python3 - "$ACF" <<'PY' 2>/dev/null
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
p = [x for x in d["plugins"] if x["name"] == "ImagePolicyWebhook"][0]
c = p.get("configuration") or yaml.safe_load(open(p["path"]))
ip = c.get("imagePolicy", c)
print(("deny " if ip.get("defaultAllow") is False else "allow ") + ip["kubeConfigFile"])
PY
)
MODE=${KUBECONF%% *}; KUBECONF=${KUBECONF#* }
if [[ "$MODE" != "deny" ]]; then
  echo "FAIL: the ImagePolicyWebhook configuration must set defaultAllow to false"
  exit 1
fi

if ! python3 - "$KUBECONF" <<'PY' >/dev/null 2>&1
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
import os
c = d["clusters"][0]["cluster"]
assert c["server"].rstrip("/") == "https://image-bouncer.k16s.local:8443/review"
ca = c.get("certificate-authority", "")
assert ca and os.path.isfile(ca) and open(ca).read() == open("/etc/k16s/image-bouncer/ca.crt").read()
PY
then
  echo "FAIL: the webhook kubeconfig must use server https://image-bouncer.k16s.local:8443/review and the backend CA file"
  exit 1
fi

OUT=$(kubectl -n img-secure run "ipw-$RANDOM" --image=nginx:latest --dry-run=server -o name 2>&1)
if [[ "$READY" != "yes" ]] || ! echo "$OUT" | grep -qi "image policy webhook"; then
  echo "FAIL: a pod with image nginx:latest in namespace img-secure is not rejected by the image policy webhook"
  exit 1
fi

if [[ "$READY" != "yes" ]] || ! api_arg enable-admission-plugins | tr ',' '\n' | grep -qx ImagePolicyWebhook || ! kubectl -n img-secure run "ipw-$RANDOM" --image=nginx:1.27-alpine --dry-run=server -o name >/dev/null 2>&1; then
  echo "FAIL: a pod with image nginx:1.27-alpine is rejected too: the kube-apiserver cannot reach the backend"
  exit 1
fi

echo "PASS: ImagePolicyWebhook is enabled, denies by default and uses the image review backend"
