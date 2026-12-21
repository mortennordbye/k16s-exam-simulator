#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=charts
DIR=/opt/course/7
STATE=/var/lib/k16s-ckad

# Remove an earlier attempt: releases, leftover objects and the files.
for r in alpha beta gamma; do
  helm uninstall $r -n $NS >/dev/null 2>&1 || true
done
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n $NS delete secrets -l owner=helm --ignore-not-found >/dev/null 2>&1 || true
kubectl -n $NS delete deployment,service,configmap -l app.kubernetes.io/name=webpage --ignore-not-found >/dev/null 2>&1 || true
kubectl -n $NS delete rs,pods -l app.kubernetes.io/name=webpage --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
rm -rf $DIR
mkdir -p $DIR/charts/webpage/templates $STATE
rm -f $STATE/m2-7-*

# A small local chart, no internet needed. The page shows the value "message".
C=$DIR/charts/webpage
cat > $C/Chart.yaml <<'EOF'
apiVersion: v2
name: webpage
description: A static web page served by nginx
type: application
version: 0.1.0
appVersion: "1.0.0"
EOF
cat > $C/values.yaml <<'EOF'
replicaCount: 1

image:
  repository: nginx
  tag: 1.27-alpine

message: welcome

service:
  type: ClusterIP
  port: 80
EOF
cat > $C/templates/configmap.yaml <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ .Release.Name }}-content
  labels:
    app.kubernetes.io/name: webpage
    app.kubernetes.io/instance: {{ .Release.Name }}
data:
  index.html: |
    {{ .Values.message }}
EOF
cat > $C/templates/deployment.yaml <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ .Release.Name }}
  labels:
    app.kubernetes.io/name: webpage
    app.kubernetes.io/instance: {{ .Release.Name }}
    helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
spec:
  replicas: {{ .Values.replicaCount }}
  selector:
    matchLabels:
      app.kubernetes.io/name: webpage
      app.kubernetes.io/instance: {{ .Release.Name }}
  template:
    metadata:
      labels:
        app.kubernetes.io/name: webpage
        app.kubernetes.io/instance: {{ .Release.Name }}
      annotations:
        checksum/message: {{ .Values.message | toString | sha256sum }}
    spec:
      terminationGracePeriodSeconds: 5
      containers:
      - name: web
        image: "{{ .Values.image.repository }}:{{ .Values.image.tag }}"
        ports:
        - name: http
          containerPort: 80
        volumeMounts:
        - name: content
          mountPath: /usr/share/nginx/html
      volumes:
      - name: content
        configMap:
          name: {{ .Release.Name }}-content
EOF
cat > $C/templates/service.yaml <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: {{ .Release.Name }}
  labels:
    app.kubernetes.io/name: webpage
    app.kubernetes.io/instance: {{ .Release.Name }}
spec:
  type: {{ .Values.service.type }}
  selector:
    app.kubernetes.io/name: webpage
    app.kubernetes.io/instance: {{ .Release.Name }}
  ports:
  - name: http
    port: {{ .Values.service.port }}
    targetPort: http
EOF
cat > $DIR/values-prod.yaml <<'EOF'
replicaCount: 2
message: production
EOF
chown -R candidate:candidate $DIR

# Three releases. gamma has message=maintenance. beta revision 2 scales it to 0.
# No --wait: the image pull goes on in the background.
helm install alpha $C -n $NS >/dev/null
helm install beta $C -n $NS >/dev/null
helm install gamma $C -n $NS --set message=maintenance >/dev/null
helm upgrade beta $C -n $NS --set replicaCount=0 >/dev/null

# Guard data: the time of revision 1 of each release, so that an uninstall plus a new install is seen.
for r in alpha beta gamma; do
  helm history $r -n $NS -o json | python3 -c 'import sys, json; print([x for x in json.load(sys.stdin) if int(x["revision"]) == 1][0]["updated"])' > $STATE/m2-7-$r-rev1
done
echo "Environment ready: Helm releases alpha, beta and gamma in namespace charts, files in /opt/course/7"
