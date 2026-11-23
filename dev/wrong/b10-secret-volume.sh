#!/usr/bin/env bash
# Wrong answer for cks-bank/b10-secret-volume: the secret volume is mounted without readOnly: true
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'YAML' | kubectl replace --force -f -
apiVersion: v1
kind: Pod
metadata:
  name: app
  namespace: orders
spec:
  containers:
  - name: app
    image: busybox:1.37
    command: ["sh", "-c", "sleep infinity"]
    volumeMounts:
    - name: db
      mountPath: /etc/db-secret
  volumes:
  - name: db
    secret:
      secretName: db-secret
YAML
kubectl -n orders wait --for=condition=Ready pod/app --timeout=60s
kubectl -n orders get secret legacy-token -o jsonpath='{.data.token}' | base64 -d > /opt/cks-secrets/legacy-token.txt
