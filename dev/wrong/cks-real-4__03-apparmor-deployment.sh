#!/usr/bin/env bash
# Wrong answer for cks-real-4/03-apparmor-deployment: profile loaded, but the file name web-guard
# is used as the profile name (the pod cannot start: profile not found)
export KUBECONFIG=/etc/kubernetes/admin.conf
apparmor_parser -r /opt/course/apparmor/web-guard
cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: guard
  namespace: apparmor-lab
spec:
  replicas: 1
  selector:
    matchLabels: {app: guard}
  template:
    metadata:
      labels: {app: guard}
    spec:
      nodeName: controlplane
      containers:
      - name: guard
        image: busybox:1.37
        command: ["sleep", "3600"]
        securityContext:
          appArmorProfile:
            type: Localhost
            localhostProfile: web-guard
YAML
kubectl -n apparmor-lab rollout status deployment guard --timeout=30s || true
