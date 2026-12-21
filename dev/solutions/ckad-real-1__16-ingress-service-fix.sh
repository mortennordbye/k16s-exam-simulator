#!/usr/bin/env bash
# Reference solution for ckad-real-1/16-ingress-service-fix
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=catalog-web
kubectl -n $NS rollout status deployment catalog --timeout=120s
kubectl -n $NS patch service catalog-svc -p '{"spec":{"selector":{"app":"catalog"},"ports":[{"port":80,"targetPort":80}]}}'
kubectl -n $NS patch ingress catalog --type=json \
  -p '[{"op":"replace","path":"/spec/rules/0/http/paths/0/backend/service/name","value":"catalog-svc"}]'
kubectl -n $NS expose deployment catalog --name=catalog-np --type=NodePort --port=80 --target-port=80 \
  --dry-run=client -o json | python3 -c '
import sys, json
s = json.load(sys.stdin); s["spec"]["ports"][0]["nodePort"] = 30081; print(json.dumps(s))' | kubectl apply -f -
sleep 3
curl -s -m 3 -H "Host: catalog.ckad.local" http://127.0.0.1:30080/
curl -s -m 3 http://127.0.0.1:30081/
