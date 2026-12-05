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
if [[ "$NS" != "logistics" ]] || ! [[ "$POD" =~ ^courier-[a-z0-9]+-[a-z0-9]{5}$ ]]; then
  echo "FAIL: $F does not hold 'namespace: <namespace>' and 'pod: <pod-name>' of the pod that empties log files"
  exit 1
fi

echo "PASS: the pod that tampers with log files was found with Falco and its deployment is scaled to 0"
