#!/usr/bin/env bash
# Reference solution for ckad-real-2/16-ingress-two-hosts
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n portal wait --for=condition=Available deployment/docs deployment/status deployment/fallback --timeout=120s
cat <<'YAML' | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: portal
  namespace: portal
spec:
  ingressClassName: traefik
  defaultBackend:
    service:
      name: fallback
      port:
        number: 80
  rules:
  - host: docs.ckad.local
    http:
      paths:
      - path: /guide
        pathType: Prefix
        backend:
          service:
            name: docs
            port:
              number: 80
  - host: status.ckad.local
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: status
            port:
              number: 8080
YAML
sleep 5
curl -s -m 3 -H "Host: docs.ckad.local" http://127.0.0.1:30080/guide/intro
curl -s -m 3 -H "Host: status.ckad.local" http://127.0.0.1:30080/health
kubectl -n portal describe ingress portal | grep -i "default backend"
