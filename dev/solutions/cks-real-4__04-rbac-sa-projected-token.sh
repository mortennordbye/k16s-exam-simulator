#!/usr/bin/env bash
# Reference solution for cks-real-4/04-rbac-sa-projected-token
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl delete clusterrolebinding scraper-edit
cat <<'YAML' | kubectl apply -f -
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: scraper-role
  namespace: monitoring
rules:
- apiGroups: [""]
  resources: ["pods", "services"]
  verbs: ["get", "list", "watch"]
- apiGroups: [""]
  resources: ["configmaps"]
  resourceNames: ["scrape-config"]
  verbs: ["get"]
YAML
kubectl -n monitoring create rolebinding scraper-rb --role=scraper-role --serviceaccount=monitoring:scraper
kubectl -n monitoring patch deployment scraper --type=strategic -p '
spec:
  template:
    spec:
      automountServiceAccountToken: false
      containers:
      - name: scraper
        volumeMounts:
        - name: scrape-token
          mountPath: /var/run/secrets/scrape
          readOnly: true
      volumes:
      - name: scrape-token
        projected:
          sources:
          - serviceAccountToken:
              path: token
              expirationSeconds: 3600'
kubectl -n monitoring rollout status deployment scraper --timeout=120s
