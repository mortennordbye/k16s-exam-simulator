#!/usr/bin/env bash
# Wrong answer for cks-real-3/14-immutable-container: mounts one shared emptyDir at all three paths instead of one volume per path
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
        - {name: scratch, mountPath: /var/cache/nginx, subPath: cache}
        - {name: scratch, mountPath: /var/run, subPath: run}
        - {name: scratch, mountPath: /tmp, subPath: tmp}
      volumes:
      - {name: scratch, emptyDir: {}}
'
kubectl -n immutable rollout status deployment frontend --timeout=180s
