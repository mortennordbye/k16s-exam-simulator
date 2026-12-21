#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=kust-prod
DIR=/opt/course/6
STATE=/var/lib/k16s-ckad
mkdir -p $STATE
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including ReplicaSets and pods (a new Deployment would adopt them).
kubectl -n $NS delete deployment shop --ignore-not-found >/dev/null
kubectl -n $NS delete service shop --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=shop --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true

rm -rf $DIR
mkdir -p $DIR/base
cat > $DIR/base/kustomization.yaml <<'EOF'
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
- deployment.yaml
- service.yaml
EOF
cat > $DIR/base/deployment.yaml <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: shop
  labels:
    app: shop
spec:
  replicas: 1
  selector:
    matchLabels:
      app: shop
  template:
    metadata:
      labels:
        app: shop
    spec:
      containers:
      - name: nginx
        image: nginx:alpine
        ports:
        - containerPort: 80
EOF
cat > $DIR/base/service.yaml <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: shop
  labels:
    app: shop
spec:
  selector:
    app: shop
  ports:
  - port: 80
    targetPort: 80
EOF
chown -R candidate:candidate $DIR
# Checksums of the base for the "do not change" check.
(cd $DIR/base && sha256sum kustomization.yaml deployment.yaml service.yaml) > $STATE/6-base.sha256
echo "Environment ready: Kustomize base in /opt/course/6/base, namespace kust-prod is empty"
