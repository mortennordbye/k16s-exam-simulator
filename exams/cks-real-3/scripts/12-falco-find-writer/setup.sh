#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

# Falco is installed by provision/profiles/cks.sh (modern eBPF, service falco).
if ! command -v falco >/dev/null || [[ ! -f /etc/systemd/system/falco.service ]]; then
  echo "falco is not installed: run provision/profiles/cks.sh" >&2
  exit 1
fi

# Default rules only: the alert comes from the stable rule "Clear Log Activities"
# (open for write with O_TRUNC of a file in /var/log). /etc/falco is not reset
# here, so a re-run of this setup does not undo the work of the other Falco task.
systemctl start falco
mkdir -p /opt/cks-falco
rm -f /opt/cks-falco/log-tamper.txt
kubectl create namespace logistics --dry-run=client -o yaml | kubectl apply -f - >/dev/null
app() { # name script
  kubectl -n logistics create configmap "$1-script" --from-literal=run.sh="$2" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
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
        volumeMounts:
        - {name: script, mountPath: /app}
      volumes:
      - name: script
        configMap: {name: $1-script}
EOF
  kubectl -n logistics scale deployment "$1" --replicas=1 >/dev/null
}
# dispatcher appends to a log (no O_TRUNC: no alert). courier empties auth.log (alert).
app dispatcher 'mkdir -p /var/log; while true; do echo "$(date) dispatched" >> /var/log/dispatch.log; sleep 5; done'
app courier    'mkdir -p /var/log; while true; do echo "$(date) delivered" >> /var/log/courier.log; : > /var/log/auth.log; sleep 6; done'
app tracker    'while true; do date > /tmp/last-seen; sleep 5; done'
app archiver   'while true; do tar -cf /tmp/archive.tar /etc/hostname 2>/dev/null; sleep 7; done'
echo "Environment ready: Falco is running on controlplane, deployments in namespace logistics"
