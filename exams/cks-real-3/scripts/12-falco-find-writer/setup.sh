#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

# Falco is installed by provision/profiles/cks.sh (modern eBPF, service falco).
if ! command -v falco >/dev/null || [[ ! -f /etc/systemd/system/falco.service ]]; then
  echo "falco is not installed: run provision/profiles/cks.sh" >&2
  exit 1
fi

K=/var/lib/k16s/tasks
mkdir -p "$K"
# Default rules only: the alert comes from the stable rule "Clear Log Activities"
# (open for write with O_TRUNC of a file in /var/log). Reset /etc/falco to the
# copy taken on the first run (shared with the other Falco tasks) and restart.
[[ -d "$K/falco-etc.orig" ]] || cp -a /etc/falco "$K/falco-etc.orig"
rm -rf /etc/falco && cp -a "$K/falco-etc.orig" /etc/falco
systemctl restart falco
date +%s > "$K/m3-12-since"
rm -f "$K/m3-12-pods"
mkdir -p /opt/cks-falco
rm -f /opt/cks-falco/log-tamper.txt
kubectl create namespace logistics --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove the per-deployment scripts of older versions of this task.
kubectl -n logistics delete configmap dispatcher-script courier-script tracker-script archiver-script \
  --ignore-not-found >/dev/null

# All deployments run the same worker script. CHANNEL (character codes of the
# output path) and LEVEL (odd: write the file new, even: append) set what a pod
# does, so the behaviour is not readable from the pod specs at a glance.
#   dispatcher: append  /var/log/dispatch.log  (no alert)
#   courier:    rewrite /var/log/auth.log      (O_TRUNC in /var/log: alert)
#   tracker:    rewrite /tmp/last-seen         (not a log file: no alert)
#   archiver:   append  /tmp/archive.idx       (no alert)
W=$(mktemp)
cat > "$W" <<'SH'
p=$(echo "$CHANNEL" | awk '{ for (i = 1; i <= NF; i++) printf "%c", $i }')
mkdir -p "${p%/*}"
while true; do
  if [ $((LEVEL % 2)) -eq 1 ]; then date > "$p"; else date >> "$p"; fi
  sleep $((5 + LEVEL % 3))
done
SH
kubectl -n logistics create configmap worker --from-file=run.sh="$W" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
rm -f "$W"
codes() { printf '%s' "$1" | od -An -tu1 | tr -s ' \n' '  ' | sed 's/^ *//; s/ *$//'; }
app() { # name path level
  cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $1
  namespace: logistics
spec:
  replicas: 1
  selector:
    matchLabels: {app: $1}
  template:
    metadata:
      labels: {app: $1}
    spec:
      nodeName: controlplane
      containers:
      - name: $1
        image: busybox:1.37
        command: ["sh", "/app/run.sh"]
        env:
        - {name: CHANNEL, value: "$(codes "$2")"}
        - {name: LEVEL, value: "$3"}
        volumeMounts:
        - {name: script, mountPath: /app}
      volumes:
      - name: script
        configMap: {name: worker}
EOF
  kubectl -n logistics scale deployment "$1" --replicas=1 >/dev/null
}
app dispatcher /var/log/dispatch.log 14
app courier    /var/log/auth.log     23
app tracker    /tmp/last-seen        41
app archiver   /tmp/archive.idx      32

# Record the names of the courier pods, so the check can compare the saved name
# with a real pod of this deployment (also after the scale-down).
N=""
for _ in $(seq 1 30); do
  N=$(kubectl -n logistics get pods -l app=courier -o jsonpath='{.items[*].metadata.name}' 2>/dev/null || true)
  [[ -n "$N" ]] && break
  sleep 1
done
echo "$N" | tr ' ' '\n' | sed '/^$/d' > "$K/m3-12-pods"
[[ -s "$K/m3-12-pods" ]] || echo "warning: no courier pod yet; the check also uses the Falco alerts and the live pods" >&2
echo "Environment ready: Falco is running on controlplane, deployments in namespace logistics"
