#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
rep() { kubectl -n logistics get deployment "$1" -o jsonpath='{.spec.replicas}/{.status.readyReplicas}' 2>/dev/null; }
F=/opt/cks-falco/log-tamper.txt

R=$(kubectl -n logistics get deployment courier -o jsonpath='{.spec.replicas}' 2>/dev/null)
N=$(kubectl -n logistics get pods -l app=courier --no-headers 2>/dev/null | wc -l)
if [[ "$R" != "0" || "$N" != "0" ]]; then
  echo "FAIL: the deployment of the pod that empties log files is not scaled to 0, or its pods still exist"
  exit 1
fi

if [[ "$(rep dispatcher)" != "1/1" || "$(rep tracker)" != "1/1" || "$(rep archiver)" != "1/1" ]]; then
  echo "FAIL: other deployments in namespace logistics (dispatcher, tracker, archiver) were changed and must still run 1 replica"
  exit 1
fi

NS=$(sed -n 's/^[[:space:]]*namespace:[[:space:]]*//p' "$F" 2>/dev/null | tr -d '[:space:]')
POD=$(sed -n 's/^[[:space:]]*pod:[[:space:]]*//p' "$F" 2>/dev/null | tr -d '[:space:]')
# Real names of courier pods: recorded at setup, reported by Falco since setup
# (rule Clear Log Activities, pods of courier), or running now (owned by a
# ReplicaSet of Deployment courier).
K=/var/lib/k16s/tasks
SINCE=$(cat "$K/m3-12-since" 2>/dev/null)
KNOWN=$( {
  cat "$K/m3-12-pods" 2>/dev/null
  if [[ -n "$SINCE" ]]; then
    journalctl -u falco --since "@$SINCE" --no-pager 2>/dev/null | grep -i 'log files were tampered' | grep 'k8s_ns_name=logistics' |
      grep -o 'k8s_pod_name=[^ ]*' | cut -d= -f2 | grep '^courier-'
  fi
  RSS=" $(kubectl -n logistics get rs -o jsonpath='{range .items[?(@.metadata.ownerReferences[0].name=="courier")]}{.metadata.name}{" "}{end}' 2>/dev/null) "
  kubectl -n logistics get pods -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.metadata.ownerReferences[0].name}{"\n"}{end}' 2>/dev/null |
    while read -r n o; do [[ -n "$o" && "$RSS" == *" $o "* ]] && echo "$n"; done
} | sort -u)
if [[ "$NS" != "logistics" || -z "$POD" ]] || ! grep -qxF -- "$POD" <<<"$KNOWN"; then
  echo "FAIL: $F does not hold 'namespace: <namespace>' and 'pod: <pod-name>' of the pod that empties log files"
  exit 1
fi

echo "PASS: the pod that tampers with log files was found with Falco and its deployment is scaled to 0"
