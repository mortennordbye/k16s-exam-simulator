#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=delivery
STATE=/var/lib/k16s-ckad
mkdir -p $STATE
rm -f $STATE/5-revision
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Remove an earlier attempt. Old ReplicaSets must go too: a new Deployment would adopt them and keep their revisions.
kubectl -n $NS delete deployment api --ignore-not-found --wait=false >/dev/null
kubectl -n $NS delete rs,pods -l app=api --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
for _ in $(seq 60); do
  left=$(kubectl -n $NS get deployment,rs -o name 2>/dev/null | grep -E '^(deployment.apps/api|replicaset.apps/api-)' || true)
  [[ -z "$left" ]] && break
  kubectl -n $NS delete rs -l app=api --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
  sleep 0.5
done
rm -rf /opt/course/5
mkdir -p /opt/course/5
chown -R candidate:candidate /opt/course/5

# Wait until the deployment controller has seen the last change (it then made the ReplicaSet of that revision).
# This does not wait for image pulls.
synced() {
  local g
  for _ in $(seq 60); do
    g=$(kubectl -n $NS get deployment api -o jsonpath='{.metadata.generation} {.status.observedGeneration}')
    [[ "${g% *}" == "${g#* }" ]] && return 0
    sleep 0.5
  done
  echo "deployment controller did not sync deployment api" >&2
  return 1
}

cat <<'YAML' | kubectl apply -f - >/dev/null
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api
  namespace: delivery
spec:
  replicas: 3
  selector:
    matchLabels: {app: api}
  template:
    metadata:
      labels: {app: api}
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine
        ports:
        - containerPort: 80
YAML
synced
# Revision 2: nginx:1.26-alpine. Revision 3: nginx:1.27-alpine again (revision 1 becomes revision 3).
# Revision 4: an image tag with a typo, the pods do not start.
kubectl -n $NS set image deployment/api nginx=nginx:1.26-alpine >/dev/null
synced
kubectl -n $NS set image deployment/api nginx=nginx:1.27-alpine >/dev/null
synced
kubectl -n $NS set image deployment/api nginx=nginx:1.27-alpne >/dev/null
synced

# Keep the revision number of nginx:1.27-alpine for the check (a rollback changes it later).
kubectl -n $NS get rs -l app=api -o json | python3 -c '
import sys, json
revs = [rs["metadata"]["annotations"]["deployment.kubernetes.io/revision"] for rs in json.load(sys.stdin)["items"]
        if rs["spec"]["template"]["spec"]["containers"][0]["image"] == "nginx:1.27-alpine"]
assert len(revs) == 1
print(revs[0])' > $STATE/5-revision.tmp
mv $STATE/5-revision.tmp $STATE/5-revision
echo "Environment ready: deployment api in namespace delivery, current revision has a broken image"
