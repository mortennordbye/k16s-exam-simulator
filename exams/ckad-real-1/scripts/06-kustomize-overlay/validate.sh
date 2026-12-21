#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=kust-prod
OVL=/opt/course/6/overlays/prod

R=$(kubectl kustomize "$OVL" 2>/dev/null)
[[ -n "$R" ]] || R='{}'

# Shared Python: the rendered objects by kind/name.
PY_R='
import sys, json, re, yaml
objs = {}
for o in yaml.safe_load_all(sys.argv[1]):
    if isinstance(o, dict) and o.get("kind"):
        objs[(o["kind"], o["metadata"]["name"])] = o
dep = objs.get(("Deployment", "shop")); svc = objs.get(("Service", "shop"))
'

if ! python3 -c "$PY_R"'
import os
k = yaml.safe_load(open(sys.argv[2] + "/kustomization.yaml"))
res = (k.get("resources") or []) + (k.get("bases") or [])
assert any(os.path.realpath(os.path.join(sys.argv[2], r)) == "/opt/course/6/base" for r in res)
assert dep and svc
assert dep["metadata"].get("namespace") == "kust-prod" and svc["metadata"].get("namespace") == "kust-prod"
' "$R" "$OVL" 2>/dev/null; then
  echo "FAIL: overlay /opt/course/6/overlays/prod/kustomization.yaml must use the base and render Deployment and Service shop in namespace kust-prod"
  exit 1
fi

if ! python3 -c "$PY_R"'
assert dep["spec"]["replicas"] == 3
cs = dep["spec"]["template"]["spec"]["containers"]
assert len(cs) == 1 and re.sub(r"^(docker\.io/)?(library/)?", "", cs[0]["image"]) == "nginx:1.27-alpine"
' "$R" 2>/dev/null; then
  echo "FAIL: the overlay must set 3 replicas and image nginx:1.27-alpine for Deployment shop"
  exit 1
fi

if ! python3 -c "$PY_R"'
assert objs
assert all((o["metadata"].get("labels") or {}).get("env") == "prod" for o in objs.values())
' "$R" 2>/dev/null; then
  echo "FAIL: the overlay must set the label env=prod on all resources"
  exit 1
fi

D=$(kubectl -n $NS get deployment shop -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
S=$(kubectl -n $NS get service shop -o json 2>/dev/null)
[[ -n "$S" ]] || S='{}'
if ! python3 -c '
import sys, json, re
d = json.loads(sys.argv[1]); s = d.get("status") or {}; svc = json.loads(sys.argv[2])
assert d["metadata"]["labels"].get("env") == "prod" and svc["metadata"]["labels"].get("env") == "prod"
cs = d["spec"]["template"]["spec"]["containers"]
assert re.sub(r"^(docker\.io/)?(library/)?", "", cs[0]["image"]) == "nginx:1.27-alpine"
assert d["spec"]["replicas"] == 3
assert s.get("observedGeneration") == d["metadata"]["generation"]
assert s.get("readyReplicas") == s.get("updatedReplicas") == s.get("replicas") == 3
' "$D" "$S" 2>/dev/null; then
  echo "FAIL: deployment shop (3 ready replicas, nginx:1.27-alpine, label env=prod) and service shop (label env=prod) must run in namespace kust-prod"
  exit 1
fi

OUT=$(cd /opt/course/6/base 2>/dev/null && sha256sum -c --quiet /var/lib/k16s-ckad/6-base.sha256 2>&1)
RC=$?
if [[ $RC -ne 0 ]]; then
  echo "FAIL: the files in /opt/course/6/base were changed: $OUT"
  exit 1
fi

echo "PASS: the prod overlay renders and runs shop in kust-prod with 3 replicas, nginx:1.27-alpine and env=prod"
