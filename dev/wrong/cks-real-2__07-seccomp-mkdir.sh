#!/usr/bin/env bash
# Wrong answer for cks-real-2/07-seccomp-mkdir: blocks only mkdir and forgets mkdirat
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /var/lib/kubelet/seccomp/profiles
cat > /var/lib/kubelet/seccomp/profiles/block-mkdir.json <<'Y'
{"defaultAction": "SCMP_ACT_ALLOW", "syscalls": [{"names": ["mkdir"], "action": "SCMP_ACT_ERRNO"}]}
Y
kubectl delete pod seccomp-mkdir --ignore-not-found --now
kubectl apply -f - <<'Y'
apiVersion: v1
kind: Pod
metadata: {name: seccomp-mkdir, namespace: default}
spec:
  nodeName: controlplane
  securityContext:
    seccompProfile: {type: Localhost, localhostProfile: profiles/block-mkdir.json}
  containers:
  - name: app
    image: busybox:latest
    command: ["sleep", "3600"]
Y
kubectl wait --for=condition=Ready pod/seccomp-mkdir --timeout=120s
