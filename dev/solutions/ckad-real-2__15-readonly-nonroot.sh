#!/usr/bin/env bash
# Reference solution for ckad-real-2/15-readonly-nonroot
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
        volumeMounts:
        - name: tmp
          mountPath: /tmp
        - name: cache
          mountPath: /var/cache/nginx
      volumes:
      - name: tmp
        emptyDir: {}
      - name: cache
        emptyDir: {}
'
kubectl -n locked rollout status deployment edge --timeout=120s
kubectl -n locked logs deploy/edge --tail=3
