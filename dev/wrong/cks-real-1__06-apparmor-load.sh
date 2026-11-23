#!/usr/bin/env bash
# Wrong answer for cks-real-1/06-apparmor-load: uses appArmorProfile RuntimeDefault instead of the loaded Localhost profile k8s-deny-etc
export KUBECONFIG=/etc/kubernetes/admin.conf
apparmor_parser -r -W /etc/apparmor.d/k8s-deny-etc
kubectl delete pod deny-etc-pod --ignore-not-found --now
kubectl apply -f - <<'Y'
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
      appArmorProfile: {type: RuntimeDefault}
Y
kubectl wait --for=condition=Ready pod/deny-etc-pod --timeout=120s
kubectl exec deny-etc-pod -c deny-etc -- sh -c 'echo test > /etc/blocked' > /opt/cks-apparmor/deny-etc-test.txt 2>&1
