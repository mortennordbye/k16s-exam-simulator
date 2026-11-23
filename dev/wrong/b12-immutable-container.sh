#!/usr/bin/env bash
# Wrong answer for cks-bank/b12-immutable-container: /var/run and /tmp share one emptyDir instead of each having its own
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n immutable patch deployment frontend --type=strategic -p '
spec:
  template:
    spec:
      containers:
      - name: nginx
        securityContext:
          readOnlyRootFilesystem: true
          allowPrivilegeEscalation: false
        volumeMounts:
        - {name: cache, mountPath: /var/cache/nginx}
        - {name: tmp, mountPath: /var/run}
        - {name: tmp, mountPath: /tmp}
      volumes:
      - {name: cache, emptyDir: {}}
      - {name: tmp, emptyDir: {}}
'
kubectl -n immutable rollout status deployment frontend --timeout=90s
