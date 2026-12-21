#!/usr/bin/env bash
# Wrong answer for ckad-real-2/04-pv-pvc: the claim has no storageClassName. It does not bind to storage-pv
# (the lab has no default StorageClass), so the writer pod stays Pending.
# Expected: checks 2, 3 and 4 fail (claim bound, deployment ready, log grows).
export KUBECONFIG=/etc/kubernetes/admin.conf
cat <<'YAML' | kubectl apply -f -
apiVersion: v1
kind: PersistentVolume
metadata:
  name: storage-pv
spec:
  capacity:
    storage: 1Gi
  accessModes: ["ReadWriteOnce"]
  storageClassName: manual
  hostPath:
    path: /opt/course/4/data
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: data-pvc
  namespace: storage
spec:
  accessModes: ["ReadWriteOnce"]
  resources:
    requests:
      storage: 500Mi
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: writer
  namespace: storage
spec:
  replicas: 1
  selector:
    matchLabels: {app: writer}
  template:
    metadata:
      labels: {app: writer}
    spec:
      nodeSelector:
        kubernetes.io/hostname: controlplane
      containers:
      - name: writer
        image: busybox:1.37
        command: ["sh", "-c", "while true; do date >> /data/log.txt; sleep 5; done"]
        volumeMounts:
        - name: data
          mountPath: /data
      volumes:
      - name: data
        persistentVolumeClaim:
          claimName: data-pvc
YAML
sleep 15
