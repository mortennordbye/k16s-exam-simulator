#!/usr/bin/env bash
# Wrong answer for ckad-real-1/03-logging-sidecar: the sidecar gets its own emptyDir.
# Expected: the shared-volume check and the sidecar log check fail.
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n ledger patch deployment ledger-api --type=strategic -p '
spec:
  template:
    spec:
      containers:
      - name: app
        volumeMounts:
        - name: logs
          mountPath: /var/log/app
      - name: log-shipper
        image: busybox:1.37
        command: ["sh", "-c", "tail -F /var/log/app/app.log"]
        volumeMounts:
        - name: shipper-logs
          mountPath: /var/log/app
      volumes:
      - name: logs
        emptyDir: {}
      - name: shipper-logs
        emptyDir: {}
'
kubectl -n ledger rollout status deployment ledger-api --timeout=120s
sleep 5
