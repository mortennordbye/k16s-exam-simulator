#!/usr/bin/env bash
# Wrong answer for cks-real-1/12-static-analysis: fixes reporting.yaml but does not apply it, so the running pod keeps hostPID and privileged
export KUBECONFIG=/etc/kubernetes/admin.conf
cat > /opt/cks-static/reporting.yaml <<'Y'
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
Y
kubesec scan /opt/cks-static/reporting.yaml
cat > /opt/cks-static/Dockerfile <<'Y'
FROM ubuntu:24.04
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates \
    && rm -rf /var/lib/apt/lists/*
RUN useradd -u 10001 -m appuser
COPY app.sh /app/app.sh
USER appuser
CMD ["/app/app.sh"]
Y
