#!/usr/bin/env bash
# Wrong answer for cks-real-4/02-immutable-find-paths: all security fields set, but no writable
# /tmp, so nginx cannot start (CrashLoopBackOff)
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n shop patch deployment catalog --type=strategic -p '
spec:
  template:
    spec:
      containers:
      - name: nginx-unprivileged
        securityContext:
          readOnlyRootFilesystem: true
          allowPrivilegeEscalation: false
          runAsNonRoot: true
          runAsUser: 101
          capabilities:
            drop: ["ALL"]'
kubectl -n shop rollout status deployment catalog --timeout=40s || true
