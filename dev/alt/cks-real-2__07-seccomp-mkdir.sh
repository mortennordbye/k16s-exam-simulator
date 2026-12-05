#!/usr/bin/env bash
# Alternative valid answer for cks-real-2/07-seccomp-mkdir: defaultAction
# SCMP_ACT_LOG, and the profile is set on the container, not on the pod.
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /var/lib/kubelet/seccomp/profiles
cat > /var/lib/kubelet/seccomp/profiles/block-mkdir.json <<'JSON'
{"defaultAction": "SCMP_ACT_LOG", "syscalls": [{"names": ["mkdir", "mkdirat"], "action": "SCMP_ACT_ERRNO"}]}
JSON
# A pod spec cannot change in place: replace a pod from an earlier answer.
kubectl delete pod seccomp-mkdir -n default --ignore-not-found --wait=true
kubectl apply -f - <<'YAML'
apiVersion: v1
kind: Pod
metadata: {name: seccomp-mkdir, namespace: default}
spec:
  nodeName: controlplane
  containers:
  - name: app
    image: busybox:latest
    command: ["sleep", "3600"]
    securityContext:
      seccompProfile: {type: Localhost, localhostProfile: profiles/block-mkdir.json}
YAML
kubectl wait --for=condition=Ready pod/seccomp-mkdir --timeout=90s
