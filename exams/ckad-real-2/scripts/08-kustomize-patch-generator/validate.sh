#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=kust-stage
OVL=/opt/course/8/overlays/staging

R=$(kubectl kustomize "$OVL" 2>/dev/null)
[[ -n "$R" ]] || R='{}'

# Shared Python: the rendered objects by kind/name, the container catalog, a memory quantity parser
# and the pattern of a generated ConfigMap name (name plus a hash suffix, or the plain name with
# disableNameSuffixHash: true). GENCM = the names of the generated ConfigMaps in the rendered output.
PY_R='
import sys, json, re, yaml
objs = {}
for o in yaml.safe_load_all(sys.argv[1]):
    if isinstance(o, dict) and o.get("kind"):
        objs[(o["kind"], o["metadata"]["name"])] = o
dep = objs.get(("Deployment", "catalog")); svc = objs.get(("Service", "catalog"))
def cont(d):
    return [c for c in d["spec"]["template"]["spec"]["containers"] if c["name"] == "catalog"][0]
def mem(q):
    m = re.fullmatch(r"([0-9.]+)([KMGT]i?|k|)", str(q))
    f = {"": 1, "k": 1e3, "K": 1e3, "M": 1e6, "G": 1e9, "T": 1e12,
         "Ki": 2**10, "Mi": 2**20, "Gi": 2**30, "Ti": 2**40}[m.group(2)]
    return float(m.group(1)) * f
GEN = re.compile(r"^catalog-config(-[a-z0-9]{10})?$")
GENCM = [name for (kind, name) in objs if kind == "ConfigMap" and GEN.match(name)]
'

if ! python3 -c "$PY_R"'
import os
k = yaml.safe_load(open(sys.argv[2] + "/kustomization.yaml"))
res = (k.get("resources") or []) + (k.get("bases") or [])
assert any(os.path.realpath(os.path.join(sys.argv[2], r)) == "/opt/course/8/base" for r in res)
assert dep and svc
assert dep["metadata"].get("namespace") == "kust-stage" and svc["metadata"].get("namespace") == "kust-stage"
' "$R" "$OVL" 2>/dev/null; then
  echo "FAIL: overlay /opt/course/8/overlays/staging/kustomization.yaml must use the base and render Deployment and Service catalog in namespace kust-stage"
  exit 1
fi

if ! python3 -c "$PY_R"'
assert mem(cont(dep)["resources"]["limits"]["memory"]) == 256 * 2**20
' "$R" 2>/dev/null; then
  echo "FAIL: the overlay must patch the memory limit of container catalog in Deployment catalog to 256Mi"
  exit 1
fi

if ! python3 -c "$PY_R"'
cms = [o for (kind, name), o in objs.items() if kind == "ConfigMap" and GEN.match(name)]
assert len(cms) == 1
cm = cms[0]
assert cm["metadata"].get("namespace") == "kust-stage"
assert (cm.get("data") or {}).get("MODE") == "staging"
refs = [e["configMapRef"]["name"] for e in cont(dep).get("envFrom") or [] if "configMapRef" in e]
assert refs == [cm["metadata"]["name"]]
' "$R" 2>/dev/null; then
  echo "FAIL: the overlay must generate ConfigMap catalog-config (configMapGenerator, literal MODE=staging) and Deployment catalog must use it"
  exit 1
fi

D=$(kubectl -n $NS get deployment catalog -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
CMS=$(kubectl -n $NS get configmaps -o json 2>/dev/null)
[[ -n "$CMS" ]] || CMS='{"items": []}'
PODS=$(kubectl -n $NS get pods -l app=catalog -o json 2>/dev/null)
[[ -n "$PODS" ]] || PODS='{"items": []}'
# The one pod that is not being deleted.
POD=$(python3 -c '
import sys, json
p = [p for p in json.loads(sys.argv[1])["items"] if not p["metadata"].get("deletionTimestamp")]
print(p[0]["metadata"]["name"] if len(p) == 1 else "")
' "$PODS" 2>/dev/null)
PENV=$(kubectl -n $NS exec "${POD:-none}" -c catalog -- env 2>/dev/null)
if ! python3 -c "$PY_R"'
d = json.loads(sys.argv[2]); s = d.get("status", {})
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("readyReplicas") == 1 and s.get("updatedReplicas") == 1 and s.get("replicas") == 1
c = cont(d)
assert mem(c["resources"]["limits"]["memory"]) == 256 * 2**20
refs = [e["configMapRef"]["name"] for e in c.get("envFrom") or [] if "configMapRef" in e]
# The live Deployment uses the ConfigMap that the overlay generates (not one made by hand).
assert len(GENCM) == 1 and refs == GENCM
cm = [x for x in json.loads(sys.argv[3])["items"] if x["metadata"]["name"] == refs[0]][0]
assert (cm.get("data") or {}).get("MODE") == "staging"
env = dict(l.split("=", 1) for l in sys.argv[4].splitlines() if "=" in l)
assert env.get("MODE") == "staging"
' "$R" "$D" "$CMS" "$PENV" 2>/dev/null; then
  echo "FAIL: deployment catalog in namespace kust-stage must run 1 ready pod with memory limit 256Mi and MODE=staging from the generated ConfigMap"
  exit 1
fi

OUT=$(cd /opt/course/8/base 2>/dev/null && sha256sum -c --quiet /var/lib/k16s-ckad/m2-8-base.sha256 2>&1)
RC=$?
if [[ $RC -ne 0 ]]; then
  echo "FAIL: the files in /opt/course/8/base were changed: $OUT"
  exit 1
fi

echo "PASS: the staging overlay patches the memory limit, generates catalog-config and runs catalog in kust-stage"
