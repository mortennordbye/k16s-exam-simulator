#!/usr/bin/env bash
# Wrong answer for ckad-real-1/12-security-context: user and group are set only in the container
# security context of app (log-agent still runs as root).
# Expected: the pod-level check and the live uid/gid check fail; the other checks pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n hardening patch deployment sec-app --type=json -p '[
  {"op":"add","path":"/spec/template/spec/containers/0/securityContext",
   "value":{"runAsUser":1000,"runAsGroup":3000,"allowPrivilegeEscalation":false,
            "capabilities":{"add":["NET_ADMIN","SYS_TIME"]}}}]'
kubectl -n hardening rollout status deployment sec-app --timeout=120s
