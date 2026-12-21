#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=observe
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -
# Remove an earlier attempt: RBAC objects, the Deployment, its ReplicaSets and pods.
kubectl -n $NS delete rolebinding,role --all --ignore-not-found >/dev/null
for crb in $(kubectl get clusterrolebindings -o jsonpath='{range .items[*]}{.metadata.name}{" "}{range .subjects[*]}{.kind}/{.namespace}/{.name}{" "}{end}{"\n"}{end}' |
             awk '/ServiceAccount\/observe\// {print $1}'); do
  kubectl delete clusterrolebinding "$crb" --ignore-not-found >/dev/null
done
kubectl -n $NS delete deployment pod-monitor --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=pod-monitor --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
kubectl -n $NS delete serviceaccount monitor-sa --ignore-not-found >/dev/null
kubectl -n $NS create serviceaccount monitor-sa
kubectl -n $NS create configmap monitor-config --from-literal=interval=5s --from-literal=target=pods \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n $NS create configmap other-config --from-literal=mode=unused \
  --dry-run=client -o yaml | kubectl apply -f -
cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: pod-monitor
  namespace: observe
spec:
  replicas: 1
  selector:
    matchLabels: {app: pod-monitor}
  template:
    metadata:
      labels: {app: pod-monitor}
    spec:
      containers:
      - name: monitor
        image: nginx:1.27-alpine
        command: ["/bin/sh", "-c"]
        args:
        - |
          D=/var/run/secrets/kubernetes.io/serviceaccount
          API=https://kubernetes.default.svc
          NS=$(cat $D/namespace)
          call() {
            T=$(cat $D/token)
            if command -v curl >/dev/null 2>&1; then
              CODE=$(curl -s -m 5 -o /tmp/body -w '%{http_code}' --cacert $D/ca.crt -H "Authorization: Bearer $T" "$API$2")
              MSG=$(tr -d '\n' < /tmp/body | sed -n 's/.*"message": *"\(.*\)", *"reason".*/\1/p' | tr -d '\\')
            else
              if wget -q -T 5 -O /tmp/body --no-check-certificate --header "Authorization: Bearer $T" "$API$2" 2>/tmp/err; then CODE=200; else CODE=error; fi
              MSG=$(cat /tmp/err)
            fi
            if [ "$CODE" = "200" ]; then
              echo "$(date +%FT%T) $1: 200 OK"
            else
              [ -n "$MSG" ] || MSG=$(head -c 300 /tmp/body | tr -d '\n')
              echo "$(date +%FT%T) $1: $CODE $MSG"
            fi
          }
          while true; do
            call "list pods" "/api/v1/namespaces/$NS/pods"
            call "get configmap monitor-config" "/api/v1/namespaces/$NS/configmaps/monitor-config"
            sleep 5
          done
YAML
# Saved for the guard check: the container (image, command, args) must not change.
mkdir -p /var/lib/k16s-ckad
kubectl -n $NS get deployment pod-monitor -o json | python3 -c '
import sys, json, hashlib
c = json.load(sys.stdin)["spec"]["template"]["spec"]["containers"][0]
print(hashlib.sha256(json.dumps([c.get("image"), c.get("command"), c.get("args")]).encode()).hexdigest())' \
  > /var/lib/k16s-ckad/13-container.sha256
echo "Environment ready: deployment pod-monitor and ServiceAccount monitor-sa in namespace observe"
