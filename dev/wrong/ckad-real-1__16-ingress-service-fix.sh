#!/usr/bin/env bash
# Wrong answer for ckad-real-1/16-ingress-service-fix: fixes the Ingress backend and the targetPort but not the
# Service selector, and lets kubectl pick a random nodePort.
# Expected: endpoints, Ingress curl, nodePort and 30180 curl checks fail (4 of 6); Ingress and guard pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=catalog-web
kubectl -n $NS patch service catalog-svc -p '{"spec":{"ports":[{"port":80,"targetPort":80}]}}'
kubectl -n $NS patch ingress catalog --type=json \
  -p '[{"op":"replace","path":"/spec/rules/0/http/paths/0/backend/service/name","value":"catalog-svc"}]'
kubectl -n $NS expose deployment catalog --name=catalog-np --type=NodePort --port=80
sleep 3
