#!/usr/bin/env bash
# Wrong answer for cks2/09-seccomp-remediate: pod replaced before the audit, so seccomp-audit/no-seccomp is missing from the list
export KUBECONFIG=/etc/kubernetes/admin.conf
mkdir -p /opt/cks2-seccomp
kubectl -n seccomp-audit delete pod no-seccomp --ignore-not-found --wait=true
cat > /opt/cks2-seccomp/no-seccomp.yaml <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: no-seccomp
  namespace: seccomp-audit
spec:
  nodeName: controlplane
  securityContext:
    seccompProfile:
      type: RuntimeDefault
  containers:
  - name: app
    image: nginx:alpine
EOF
kubectl apply -f /opt/cks2-seccomp/no-seccomp.yaml
kubectl -n seccomp-audit wait --for=condition=Ready pod/no-seccomp --timeout=120s
kubectl get pods -A --no-headers -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,SECCOMP:.spec.securityContext.seccompProfile.type | awk '$3=="<none>" || $3=="Unconfined" {print $1"/"$2}' > /opt/cks2-seccomp/pods-without-seccomp.txt
