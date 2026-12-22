#!/usr/bin/env bash
# Wrong answer for ckad-real-2/15-readonly-nonroot: all securityContext fields are right, but no emptyDir.
# nginx cannot write /tmp and the new pods crash; the old pods keep running.
# Expected: 3, 4 (no ready read-only pods that serve; no read-only pod to test). 1, 2, 5 pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n locked patch deployment edge --type=strategic -p '
spec:
  template:
    spec:
      containers:
      - name: edge
        securityContext:
          runAsNonRoot: true
          readOnlyRootFilesystem: true
          allowPrivilegeEscalation: false
          capabilities:
            drop: ["ALL"]
'
kubectl -n locked rollout status deployment edge --timeout=30s || true
kubectl -n locked logs deploy/edge --tail=3 || true
