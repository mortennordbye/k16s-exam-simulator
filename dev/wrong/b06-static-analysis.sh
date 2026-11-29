#!/usr/bin/env bash
# Wrong answer for cks-bank/b06-static-analysis: the manifest is fixed but the running pod is not replaced, so the live pod still has critical findings
export KUBECONFIG=/etc/kubernetes/admin.conf
cat > /opt/cks-static/reporting.yaml <<'YAML'
apiVersion: v1
kind: Pod
metadata:
  name: reporting
  namespace: static
  labels:
    app: reporting
spec:
  containers:
  - name: app
    image: nginxinc/nginx-unprivileged:1.27-alpine
    ports:
    - containerPort: 8080
    resources:
      limits:
        memory: 128Mi
    securityContext:
      runAsNonRoot: true
      allowPrivilegeEscalation: false
      capabilities:
        drop: ["ALL"]
YAML
kubectl apply -f /opt/cks-static/reporting.yaml || true
sed -i -e 's/^FROM ubuntu:latest/FROM ubuntu:24.04/' -e '/DB_PASSWORD/d' -e 's/^USER root/USER appuser/' /opt/cks-static/Dockerfile
