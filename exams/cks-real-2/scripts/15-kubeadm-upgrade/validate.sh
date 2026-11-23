#!/usr/bin/env bash
# Runs as root on controlplane. Checks the second cluster over ssh.
R() { ssh -o BatchMode=yes -o ConnectTimeout=5 cilium-cp "$@" 2>/dev/null; }
RK() { R "kubectl --kubeconfig /etc/kubernetes/admin.conf $*"; }

if [[ "$(R kubeadm version -o short)" != v1.37.* ]]; then
  echo "FAIL: kubeadm on cilium-cp is not v1.37 (got: $(R kubeadm version -o short))"
  exit 1
fi

APISERVER=$(RK "-n kube-system get pod kube-apiserver-cilium-cp -o jsonpath='{.spec.containers[0].image}'")
SERVER=$(RK "version -o json" | python3 -c 'import sys,json; print(json.load(sys.stdin)["serverVersion"]["gitVersion"])' 2>/dev/null)
if [[ "$SERVER" != v1.37.* || "$APISERVER" != *:v1.37.* ]]; then
  echo "FAIL: the control plane of cluster cilium does not run v1.37 (apiserver: ${SERVER:-unknown}, image: ${APISERVER:-unknown})"
  exit 1
fi

if [[ "$(RK "get node cilium-cp -o jsonpath='{.status.nodeInfo.kubeletVersion}'")" != v1.37.* ]]; then
  echo "FAIL: the kubelet on node cilium-cp is not v1.37"
  exit 1
fi

CLIENT=$(R "kubectl version --client -o json" | python3 -c 'import sys,json; print(json.load(sys.stdin)["clientVersion"]["gitVersion"])' 2>/dev/null)
if [[ "$CLIENT" != v1.37.* ]]; then
  echo "FAIL: kubectl on cilium-cp is not v1.37 (got: ${CLIENT:-unknown})"
  exit 1
fi

NODE=$(RK "get node cilium-cp -o jsonpath='{.spec.unschedulable}/{.status.conditions[?(@.type==\"Ready\")].status}'")
DNS=$(RK "-n kube-system get deploy coredns -o jsonpath='{.status.readyReplicas}'")
if [[ "$NODE" != "/True" || "${DNS:-0}" -lt 1 ]]; then
  echo "FAIL: node cilium-cp is not Ready and schedulable (uncordoned), or CoreDNS is not ready (node: $NODE, coredns ready: ${DNS:-0})"
  exit 1
fi

HELD=$(R apt-mark showhold | sort | tr '\n' ' ')
if [[ "$HELD" != *kubeadm* || "$HELD" != *kubectl* || "$HELD" != *kubelet* ]]; then
  echo "FAIL: kubeadm, kubelet and kubectl are not all on hold on cilium-cp (held: ${HELD:-none})"
  exit 1
fi

if ! R "grep -q 'cilium-cp' /opt/cks-upgrade/nodes.txt && grep -q 'v1\.37\.' /opt/cks-upgrade/nodes.txt"; then
  echo "FAIL: /opt/cks-upgrade/nodes.txt on cilium-cp does not hold the kubectl get nodes output with v1.37"
  exit 1
fi

if ! R "grep -qE '^[^#]*/core:/stable:/v1\.37/' /etc/apt/sources.list.d/kubernetes.list && ! grep -qE '^[^#]*/core:/stable:/v1\.36/' /etc/apt/sources.list.d/kubernetes.list"; then
  echo "FAIL: /etc/apt/sources.list.d/kubernetes.list on cilium-cp does not point to the v1.37 repository (and not to v1.36)"
  exit 1
fi

LATEST=$(R "apt-cache madison kubeadm" | awk -F'|' '{gsub(/ /, "", $2); print $2}' | grep -E '^1\.37\.' | sed 's/-.*//' | sort -V | tail -1)
SERVERV=$(RK "version -o json" | python3 -c 'import sys,json; print(json.load(sys.stdin)["serverVersion"]["gitVersion"])' 2>/dev/null)
if [[ -z "$LATEST" || "$SERVERV" != "v$LATEST" ]]; then
  echo "FAIL: the control plane does not run the latest v1.37 patch release (latest: v${LATEST:-unknown}, running: ${SERVERV:-unknown})"
  exit 1
fi

KUBELETV=$(RK "get node cilium-cp -o jsonpath='{.status.nodeInfo.kubeletVersion}'")
KUBECTLV=$(R "kubectl version --client -o json" | python3 -c 'import sys,json; print(json.load(sys.stdin)["clientVersion"]["gitVersion"])' 2>/dev/null)
KUBEADMV=$(R kubeadm version -o short)
if [[ -z "$SERVERV" || "$KUBELETV" != "$SERVERV" || "$KUBECTLV" != "$SERVERV" || "$KUBEADMV" != "$SERVERV" ]]; then
  echo "FAIL: kubeadm, kubelet and kubectl do not have the same version as the control plane (control plane: ${SERVERV:-unknown}, kubeadm: ${KUBEADMV:-unknown}, kubelet: ${KUBELETV:-unknown}, kubectl: ${KUBECTLV:-unknown})"
  exit 1
fi

echo "PASS: cluster cilium runs v1.37 (kubeadm, control plane, kubelet, kubectl) and node cilium-cp is uncordoned"
