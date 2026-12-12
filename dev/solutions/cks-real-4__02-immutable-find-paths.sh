#!/usr/bin/env bash
# Reference solution for cks-real-4/02-immutable-find-paths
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
            drop: ["ALL"]
        volumeMounts:
        - name: tmp
          mountPath: /tmp
      volumes:
      - name: tmp
        emptyDir: {}'
kubectl -n shop rollout status deployment catalog --timeout=120s
