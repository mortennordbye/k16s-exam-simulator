#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=legacy
F=/opt/course/8/legacy.yaml

# The file: all five objects, each in its current API version, and the API server accepts it.
kubectl apply --dry-run=server -f $F >/dev/null 2>&1 && DRY_OK=yes || DRY_OK=no
if ! python3 -c '
import sys, yaml
want = {("Service", "legacy-web"): "v1", ("Deployment", "legacy-web"): "apps/v1",
        ("Ingress", "legacy-web"): "networking.k8s.io/v1", ("CronJob", "legacy-cleanup"): "batch/v1",
        ("PodDisruptionBudget", "legacy-web"): "policy/v1"}
seen = {}
for d in yaml.safe_load_all(open(sys.argv[1])):
    if isinstance(d, dict):
        seen[(d.get("kind"), (d.get("metadata") or {}).get("name"))] = d.get("apiVersion")
for k, v in want.items():
    assert seen.get(k) == v, k
assert sys.argv[2] == "yes"
' "$F" "$DRY_OK" 2>/dev/null; then
  echo "FAIL: $F must hold all five objects in current API versions and pass kubectl apply --dry-run=server"
  exit 1
fi

DEP=$(kubectl -n $NS get deployment legacy-web -o json 2>/dev/null)
EPS=$(kubectl -n $NS get endpointslices -l kubernetes.io/service-name=legacy-web -o json 2>/dev/null)
DEP_SAVED=no; k16s_saved_matches $F deployment legacy-web $NS 2>/dev/null && DEP_SAVED=yes
if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status", {}); t = d["spec"]["template"]
assert d["spec"]["replicas"] == 2
assert t["metadata"]["labels"].get("app") == "legacy-web"
assert t["spec"]["containers"][0]["image"] == "nginx:1.27-alpine"
assert s.get("readyReplicas") == 2 and s.get("updatedReplicas") == 2 and s.get("replicas") == 2
ready = 0
for es in json.loads(sys.argv[2])["items"]:
    for e in es.get("endpoints") or []:
        if (e.get("conditions") or {}).get("ready"):
            ready += 1
assert ready == 2
assert sys.argv[3] == "yes"
' "$DEP" "$EPS" "$DEP_SAVED" 2>/dev/null; then
  echo "FAIL: deployment legacy-web must run 2 ready nginx:1.27-alpine pods behind Service legacy-web, applied from $F"
  exit 1
fi

ING=$(kubectl -n $NS get ingress legacy-web -o json 2>/dev/null)
ING_SAVED=no; k16s_saved_matches $F ingress legacy-web $NS 2>/dev/null && ING_SAVED=yes
if ! python3 -c '
import sys, json
i = json.loads(sys.argv[1])
rules = i["spec"]["rules"]
assert len(rules) == 1 and not rules[0].get("host")
paths = rules[0]["http"]["paths"]
assert len(paths) == 1
p = paths[0]
assert p["path"] == "/legacy" and p["pathType"] == "Prefix"
svc = p["backend"]["service"]
assert svc["name"] == "legacy-web" and svc["port"].get("number") == 80
assert sys.argv[2] == "yes"
' "$ING" "$ING_SAVED" 2>/dev/null; then
  echo "FAIL: ingress legacy-web must route path /legacy (pathType Prefix) to service legacy-web port 80, applied from $F"
  exit 1
fi

CJ=$(kubectl -n $NS get cronjob legacy-cleanup -o json 2>/dev/null)
CJ_SAVED=no; k16s_saved_matches $F cronjob legacy-cleanup $NS 2>/dev/null && CJ_SAVED=yes
if ! python3 -c '
import sys, json
c = json.loads(sys.argv[1])["spec"]
assert c["schedule"] == "*/30 * * * *"
ctr = c["jobTemplate"]["spec"]["template"]["spec"]["containers"][0]
assert ctr["image"] == "busybox:1.37"
assert ctr["command"] == ["sh", "-c", "echo cleanup done"]
assert sys.argv[2] == "yes"
' "$CJ" "$CJ_SAVED" 2>/dev/null; then
  echo "FAIL: cronjob legacy-cleanup must exist with schedule */30 * * * * and its busybox:1.37 container, applied from $F"
  exit 1
fi

PDB=$(kubectl -n $NS get pdb legacy-web -o json 2>/dev/null)
PDB_SAVED=no; k16s_saved_matches $F poddisruptionbudget legacy-web $NS 2>/dev/null && PDB_SAVED=yes
if ! python3 -c '
import sys, json
p = json.loads(sys.argv[1])["spec"]
assert p.get("minAvailable") == 1 and "maxUnavailable" not in p
assert p["selector"].get("matchLabels") == {"app": "legacy-web"}
assert sys.argv[2] == "yes"
' "$PDB" "$PDB_SAVED" 2>/dev/null; then
  echo "FAIL: poddisruptionbudget legacy-web must keep minAvailable 1 for pods app=legacy-web, applied from $F"
  exit 1
fi

echo "PASS: $F uses current API versions and all its objects run in namespace legacy"
