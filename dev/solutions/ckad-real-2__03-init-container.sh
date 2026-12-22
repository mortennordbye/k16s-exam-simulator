#!/usr/bin/env bash
# Reference solution for ckad-real-2/03-init-container
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n bootstrap patch deployment portal --type=strategic -p '
spec:
  template:
    spec:
      initContainers:
      - name: fetch
        image: busybox:1.37
        command: ["sh", "-c", "echo \"portal ready\" > /work/index.html"]
        volumeMounts:
        - name: site
          mountPath: /work
      containers:
      - name: nginx
        volumeMounts:
        - name: site
          mountPath: /usr/share/nginx/html
      volumes:
      - name: site
        emptyDir: {}
'
kubectl -n bootstrap rollout status deployment portal --timeout=120s
# Wait until the old pod is gone.
for _ in $(seq 60); do
  n=$(kubectl -n bootstrap get pods -l app=portal --no-headers 2>/dev/null | wc -l)
  [[ $n -eq 1 ]] && break
  sleep 2
done
ip=$(kubectl -n bootstrap get pods -l app=portal -o jsonpath='{.items[0].status.podIP}')
curl -s --max-time 4 "http://$ip/"
