#!/usr/bin/env bash
# Wrong answer for cks-real-3/14-immutable-nonroot: sets only runAsUser (group stays from the image)
# and mounts only /tmp (no own volume for /var/cache/nginx)
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n checkout patch deployment cart-api --type=strategic -p '
spec:
  template:
    spec:
      containers:
      - name: api
        securityContext:
          runAsUser: 20001
          readOnlyRootFilesystem: true
          allowPrivilegeEscalation: false
          capabilities:
            drop: ["ALL"]
        volumeMounts:
        - {name: tmp, mountPath: /tmp}
      volumes:
      - {name: tmp, emptyDir: {}}
'
kubectl -n checkout rollout status deployment cart-api --timeout=180s
kubectl -n checkout exec deploy/cart-api -- id
