#!/usr/bin/env bash
# Wrong answer for cks/06-apparmor-load: exec output saved without 2>&1, so the file misses the Permission denied text
export KUBECONFIG=/etc/kubernetes/admin.conf
apparmor_parser -r -W /etc/apparmor.d/k8s-deny-etc
kubectl delete pod deny-etc-pod --ignore-not-found --wait=true
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata: {name: deny-etc-pod, namespace: default}
spec:
  nodeName: controlplane
  containers:
  - name: deny-etc
    image: busybox:latest
    command: ["sleep", "3600"]
    securityContext:
      appArmorProfile: {type: Localhost, localhostProfile: k8s-deny-etc}
EOF
kubectl wait --for=condition=Ready pod/deny-etc-pod --timeout=120s
mkdir -p /opt/cks-apparmor
kubectl exec deny-etc-pod -- sh -c 'echo test > /etc/blocked 2>&1; echo done' > /opt/cks-apparmor/deny-etc-test.txt 
cat /opt/cks-apparmor/deny-etc-test.txt
