#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=telemetry
STATE=/var/lib/k16s-ckad
mkdir -p $STATE /opt/course
kubectl create namespace $NS --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# CKS Mock 3 task 08 also uses this namespace: remove its Pod Security labels and workloads.
for m in enforce audit warn; do
  kubectl label namespace $NS "pod-security.kubernetes.io/$m-" "pod-security.kubernetes.io/$m-version-" >/dev/null 2>&1 || true
done
kubectl -n $NS delete deployment,daemonset,statefulset --all --ignore-not-found >/dev/null
kubectl -n $NS delete rs,pods --all --ignore-not-found --grace-period=0 --force >/dev/null 2>&1 || true
rm -rf /opt/course/10
mkdir -p /opt/course/10
chown -R candidate:candidate /opt/course/10

# Three pods with the same image. One of them (chosen at random) runs a busy loop.
# The CPU limit keeps the busy loop from starving the node.
NAMES=(ingest-blue ingest-green ingest-red)
BUSY=${NAMES[$((RANDOM % 3))]}
echo "$BUSY" > $STATE/m2-10-busy
for n in "${NAMES[@]}"; do
  # shellcheck disable=SC2016
  if [[ "$n" == "$BUSY" ]]; then
    WORK='while true; do i=$((i+1)); done'
  else
    WORK='while true; do sleep 5; done'
  fi
  cat <<YAML | kubectl apply -f - >/dev/null
apiVersion: v1
kind: Pod
metadata:
  name: $n
  namespace: $NS
  labels:
    app: ingest
spec:
  terminationGracePeriodSeconds: 0
  containers:
  - name: ingest
    image: busybox:1.37
    command: ["sh", "-c", 'i=0; echo "ingest started"; $WORK']
    resources:
      requests:
        cpu: 20m
        memory: 16Mi
      limits:
        cpu: 300m
        memory: 32Mi
YAML
done

# Pod multi: container app writes request lines, container audit writes audit lines.
cat <<'YAML' | kubectl apply -f - >/dev/null
apiVersion: v1
kind: Pod
metadata:
  name: multi
  namespace: telemetry
  labels:
    app: multi
spec:
  terminationGracePeriodSeconds: 0
  containers:
  - name: app
    image: busybox:1.37
    command:
    - sh
    - -c
    - |
      echo "app: server started on port 8080"
      n=0
      while true; do
        n=$((n+1))
        echo "app: GET /api/items/$n 200"
        sleep 7
      done
  - name: audit
    image: busybox:1.37
    command:
    - sh
    - -c
    - |
      echo "audit: logger started"
      echo "audit: user=admin action=login"
      echo "audit: user=admin action=create-item"
      n=0
      while true; do
        n=$((n+1))
        for u in alice bob carol; do
          echo "audit: user=$u action=read-item id=$n"
          sleep 5
        done
      done
YAML
echo "Environment ready: pods ingest-blue, ingest-green, ingest-red and multi in namespace telemetry"
