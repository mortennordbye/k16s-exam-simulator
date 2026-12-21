#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=releases
DIR=/opt/course/7/charts

# Remove an earlier attempt: releases, leftover objects and the chart files.
for r in webapp webapp-old api; do
  helm uninstall $r -n $NS >/dev/null 2>&1 || true
done
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n $NS delete secrets -l owner=helm --ignore-not-found >/dev/null 2>&1 || true
kubectl -n $NS delete deployment,service -l app.kubernetes.io/name=webapp --ignore-not-found >/dev/null 2>&1 || true
kubectl -n $NS delete rs,pods -l app.kubernetes.io/name=webapp --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
rm -rf /opt/course/7

# write_chart DIR VERSION APPVERSION: a small local chart, no internet needed.
write_chart() {
  local d="$1" version="$2" appversion="$3"
  mkdir -p "$d/templates"
  cat > "$d/Chart.yaml" <<EOF
apiVersion: v2
name: webapp
description: A small nginx web application
type: application
version: $version
appVersion: "$appversion"
EOF
  cat > "$d/values.yaml" <<'EOF'
replicaCount: 1

image:
  repository: nginx
  tag: 1.27-alpine

service:
  type: ClusterIP
  port: 80
EOF
  cat > "$d/templates/deployment.yaml" <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ .Release.Name }}
  labels:
    app.kubernetes.io/name: webapp
    app.kubernetes.io/instance: {{ .Release.Name }}
    helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
spec:
  replicas: {{ .Values.replicaCount }}
  selector:
    matchLabels:
      app.kubernetes.io/name: webapp
      app.kubernetes.io/instance: {{ .Release.Name }}
  template:
    metadata:
      labels:
        app.kubernetes.io/name: webapp
        app.kubernetes.io/instance: {{ .Release.Name }}
    spec:
      containers:
      - name: web
        image: "{{ .Values.image.repository }}:{{ .Values.image.tag }}"
        ports:
        - name: http
          containerPort: 80
EOF
  cat > "$d/templates/service.yaml" <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: {{ .Release.Name }}
  labels:
    app.kubernetes.io/name: webapp
    app.kubernetes.io/instance: {{ .Release.Name }}
    helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
spec:
  type: {{ .Values.service.type }}
  selector:
    app.kubernetes.io/name: webapp
    app.kubernetes.io/instance: {{ .Release.Name }}
  ports:
  - name: http
    port: {{ .Values.service.port }}
    targetPort: http
EOF
}

# Version 0.1.0 as a chart directory, version 0.2.0 only as a packaged chart.
write_chart $DIR/webapp 0.1.0 1.0.0
TMP=$(mktemp -d)
write_chart "$TMP/webapp" 0.2.0 1.1.0
helm package "$TMP/webapp" -d $DIR >/dev/null
rm -rf "$TMP"
chown -R candidate:candidate /opt/course/7

# Two releases of chart 0.1.0. No --wait: the image pull goes on in the background.
helm install webapp $DIR/webapp -n $NS >/dev/null
helm install webapp-old $DIR/webapp -n $NS >/dev/null
# Guard data: the time of revision 1, so that an uninstall plus a new install is seen.
mkdir -p /var/lib/k16s-ckad
helm history webapp -n $NS -o json | python3 -c 'import sys, json; print([x for x in json.load(sys.stdin) if int(x["revision"]) == 1][0]["updated"])' > /var/lib/k16s-ckad/7-rev1
echo "Environment ready: Helm releases webapp and webapp-old in namespace releases, charts in /opt/course/7/charts"
