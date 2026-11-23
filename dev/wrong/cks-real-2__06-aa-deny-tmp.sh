#!/usr/bin/env bash
# Wrong answer for cks-real-2/06-aa-deny-tmp: uses the file name "profile" as localhostProfile instead of the profile name inside the file
export KUBECONFIG=/etc/kubernetes/admin.conf
apparmor_parser -r -W /opt/cks2-apparmor/profile
kubectl -n apparmor-hosts delete pod hosts-check --ignore-not-found --now
kubectl apply -f - <<'Y'
apiVersion: v1
kind: Pod
metadata: {name: hosts-check, namespace: apparmor-hosts}
spec:
  nodeName: controlplane
  containers:
  - name: app
    image: busybox:1.37
    command: ["sleep", "3600"]
    securityContext:
      appArmorProfile: {type: Localhost, localhostProfile: profile}
Y
kubectl -n apparmor-hosts wait --for=condition=Ready pod/hosts-check --timeout=30s
