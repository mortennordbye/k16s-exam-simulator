#!/usr/bin/env bash
# Reference solution for ckad-real-1/03-logging-sidecar
set -eo pipefail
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
        - name: logs
          mountPath: /var/log/app
      volumes:
      - name: logs
        emptyDir: {}
'
kubectl -n ledger rollout status deployment ledger-api --timeout=120s
sleep 5
kubectl -n ledger logs deploy/ledger-api -c log-shipper --tail=3 || true
