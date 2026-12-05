#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=marketplace

mkdir -p /opt/cks-trivy
rm -f /opt/cks-trivy/critical-deployments.txt
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f -

dep() { # name, then container specs name=image[=sleep]
  local name="$1"; shift
  {
    cat <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $name
  namespace: $NS
spec:
  replicas: 1
  selector:
    matchLabels: {app: $name}
  template:
    metadata:
      labels: {app: $name}
    spec:
      terminationGracePeriodSeconds: 3
      containers:
YAML
    for c in "$@"; do
      IFS='=' read -r cname cimg csleep <<<"$c"
      echo "      - name: $cname"
      echo "        image: $cimg"
      if [[ -n "$csleep" ]]; then echo '        command: ["sleep", "infinity"]'; fi
    done
  } | kubectl apply -f -
  # apply keeps a replica count changed in an earlier run: reset it
  kubectl -n $NS scale deployment "$name" --replicas=1 >/dev/null
}

dep gateway    web=nginx:1.14.0
dep checkout   app=busybox:1.37=sleep cache=redis:5.0.0
dep catalog-ui httpd=httpd:2.4.39
dep ledger     ledger=registry.k8s.io/pause:3.10
dep reports    worker=busybox:1.37=sleep
echo "Environment ready: 5 deployments in namespace $NS"
