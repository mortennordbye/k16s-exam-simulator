#!/usr/bin/env bash
# Reference solution for cks/08-hardened-pod
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks-security
cat > /opt/cks-security/hardened.yaml <<'EOF'
apiVersion: v1
kind: Pod
metadata: {name: hardened, namespace: default}
spec:
  nodeName: controlplane
  securityContext:
    seccompProfile: {type: RuntimeDefault}
  containers:
  - name: app
    image: nginx:alpine
    securityContext:
      appArmorProfile: {type: Localhost, localhostProfile: k8s-no-proc-write}
EOF
kubectl delete pod hardened --ignore-not-found --wait=true
kubectl apply -f /opt/cks-security/hardened.yaml
kubectl wait --for=condition=Ready pod/hardened --timeout=120s
