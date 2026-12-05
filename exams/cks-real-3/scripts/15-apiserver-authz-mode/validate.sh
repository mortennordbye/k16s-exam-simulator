#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf

APISERVER_ARGS=$(ps -eo args | grep -E '^kube-apiserver ' | head -1 | tr ' ' '\n')
api_arg() { echo "$APISERVER_ARGS" | grep -E "^--$1=" | tail -1 | cut -d= -f2-; }
SA=system:serviceaccount:team-analytics:report-bot

READY=no
kubectl get --raw=/readyz >/dev/null 2>&1 && READY=yes

if [[ "$READY" != "yes" ]]; then
  echo "FAIL: kube-apiserver is not running or not ready"
  exit 1
fi

if [[ "$(api_arg authorization-mode)" != "Node,RBAC" ]]; then
  echo "FAIL: kube-apiserver does not run with authorization modes Node,RBAC (now: $(api_arg authorization-mode))"
  exit 1
fi

S1=$(kubectl auth can-i list secrets -n team-analytics --as "$SA" 2>/dev/null)
S2=$(kubectl auth can-i list secrets -A --as "$SA" 2>/dev/null)
if [[ "$READY" != "yes" || "$S1" != "no" || "$S2" != "no" ]]; then
  echo "FAIL: ServiceAccount team-analytics/report-bot can still list Secrets"
  exit 1
fi

P1=$(kubectl auth can-i list pods -n team-analytics --as "$SA" 2>/dev/null)
if [[ "$P1" != "yes" ]]; then
  echo "FAIL: ServiceAccount team-analytics/report-bot lost what its RBAC Role allows (list pods in team-analytics)"
  exit 1
fi

if ! api_arg enable-admission-plugins | tr ',' '\n' | grep -qx NodeRestriction; then
  echo "FAIL: NodeRestriction is not in the enabled admission plugins of the running kube-apiserver"
  exit 1
fi

# NodeRestriction in effect: the kubelet identity of controlplane must not set a
# node-restriction.kubernetes.io/ label on its own node, nor change another node.
OTHER=$(kubectl get nodes -o name 2>/dev/null | grep -v '/controlplane$' | head -1 | cut -d/ -f2)
OUT1=$(kubectl --kubeconfig /etc/kubernetes/kubelet.conf label node controlplane node-restriction.kubernetes.io/k16s-probe=x --overwrite --dry-run=server 2>&1)
OUT2=$(kubectl --kubeconfig /etc/kubernetes/kubelet.conf label node "${OTHER:-node01}" k16s-probe=x --overwrite --dry-run=server 2>&1)
if [[ "$READY" != "yes" ]] || ! echo "$OUT1" | grep -qi 'forbidden' || ! echo "$OUT2" | grep -qi 'forbidden'; then
  echo "FAIL: the kubelet of controlplane can still set restricted labels or change another node: NodeRestriction is not active"
  exit 1
fi

# Guard: the admission plugins that were enabled at setup (recorded without
# NodeRestriction) must still be enabled: listed in --enable-admission-plugins, or
# on by default and not in --disable-admission-plugins.
KEEP=$(cat /var/lib/k16s/tasks/m3-15-plugins 2>/dev/null)
ON=",$(api_arg enable-admission-plugins),"
OFF=",$(api_arg disable-admission-plugins),"
DEF=",CertificateApproval,CertificateSigning,CertificateSubjectRestriction,DefaultIngressClass,DefaultStorageClass,DefaultTolerationSeconds,LimitRanger,MutatingAdmissionWebhook,NamespaceLifecycle,PersistentVolumeClaimResize,PodSecurity,Priority,ResourceQuota,RuntimeClass,ServiceAccount,StorageObjectInUseProtection,TaintNodesByCondition,ValidatingAdmissionPolicy,ValidatingAdmissionWebhook,"
MISSING=""
for p in ${KEEP//,/ }; do
  [[ "$ON" == *",$p,"* ]] && continue
  [[ "$DEF" == *",$p,"* && "$OFF" != *",$p,"* ]] && continue
  MISSING="$MISSING $p"
done
if [[ -z "$APISERVER_ARGS" || -n "$MISSING" ]]; then
  echo "FAIL: admission plugins that were enabled before must stay enabled (missing:${MISSING:- kube-apiserver not running})"
  exit 1
fi

echo "PASS: kube-apiserver authorizes with Node,RBAC and NodeRestriction is active"
