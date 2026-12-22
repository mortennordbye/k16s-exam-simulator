#!/usr/bin/env bash
# Wrong answer for ckad-real-2/03-init-container: fetch writes into volume site, but container nginx
# does not mount it (the default page stays).
# Expected: checks 2 and 5 fail (nginx mount, curl).
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n bootstrap patch deployment portal --type=strategic -p '
spec:
  template:
    spec:
      initContainers:
      - name: fetch
        image: busybox:1.37
        command: ["sh", "-c", "echo \"portal ready\" > /usr/share/nginx/html/index.html"]
        volumeMounts:
        - name: site
          mountPath: /usr/share/nginx/html
      volumes:
      - name: site
        emptyDir: {}
'
kubectl -n bootstrap rollout status deployment portal --timeout=120s
for _ in $(seq 60); do
  n=$(kubectl -n bootstrap get pods -l app=portal --no-headers 2>/dev/null | wc -l)
  [[ $n -eq 1 ]] && break
  sleep 2
done
