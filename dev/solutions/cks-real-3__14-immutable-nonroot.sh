#!/usr/bin/env bash
# Reference solution for cks-real-3/14-immutable-nonroot
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n checkout patch deployment cart-api --type=strategic -p '
spec:
  template:
    spec:
      securityContext:
        runAsUser: 20001
        runAsGroup: 20001
        runAsNonRoot: true
      containers:
      - name: api
        securityContext:
          readOnlyRootFilesystem: true
          allowPrivilegeEscalation: false
          capabilities:
            drop: ["ALL"]
        volumeMounts:
        - {name: tmp, mountPath: /tmp}
        - {name: cache, mountPath: /var/cache/nginx}
      volumes:
      - {name: tmp, emptyDir: {}}
      - {name: cache, emptyDir: {}}
'
kubectl -n checkout rollout status deployment cart-api --timeout=180s
kubectl -n checkout get pods
kubectl -n checkout exec deploy/cart-api -- id
