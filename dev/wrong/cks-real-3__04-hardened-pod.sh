#!/usr/bin/env bash
# Wrong answer for cks-real-3/04-hardened-pod: sets seccomp RuntimeDefault on the container instead of at pod level
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-security
cat > /opt/cks-security/hardened.yaml <<'Y'
apiVersion: v1
kind: Pod
metadata: {name: hardened, namespace: default}
spec:
  nodeName: controlplane
  containers:
  - name: app
    image: nginx:alpine
    securityContext:
      seccompProfile: {type: RuntimeDefault}
      appArmorProfile: {type: Localhost, localhostProfile: k8s-no-proc-write}
Y
kubectl delete pod hardened --ignore-not-found --now
kubectl apply -f /opt/cks-security/hardened.yaml
kubectl wait --for=condition=Ready pod/hardened --timeout=120s
