#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=kust-stage
DIR=/opt/course/8
STATE=/var/lib/k16s-ckad
mkdir -p $STATE
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt, including ReplicaSets and pods (a new Deployment would adopt them)
# and the generated ConfigMaps.
kubectl -n $NS delete deployment catalog --ignore-not-found >/dev/null
kubectl -n $NS delete service catalog --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods -l app=catalog --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
CMS=$(kubectl -n $NS get configmaps -o name 2>/dev/null | grep '^configmap/catalog-config' || true)
if [[ -n "$CMS" ]]; then
  # shellcheck disable=SC2086
  kubectl -n $NS delete $CMS --ignore-not-found >/dev/null
fi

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
  name: catalog
  labels:
    app: catalog
spec:
  replicas: 1
  selector:
    matchLabels:
      app: catalog
  template:
    metadata:
      labels:
        app: catalog
    spec:
      containers:
      - name: catalog
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
        envFrom:
        - configMapRef:
            name: catalog-config
        resources:
          requests:
            cpu: 50m
            memory: 64Mi
          limits:
            cpu: 200m
            memory: 128Mi
EOF
cat > $DIR/base/service.yaml <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: catalog
  labels:
    app: catalog
spec:
  selector:
    app: catalog
  ports:
  - port: 80
    targetPort: 80
EOF
chown -R candidate:candidate $DIR
# Checksums of the base for the "do not change" check.
(cd $DIR/base && sha256sum kustomization.yaml deployment.yaml service.yaml) > $STATE/m2-8-base.sha256
echo "Environment ready: Kustomize base in /opt/course/8/base, namespace kust-stage is empty"
