#!/usr/bin/env bash
set -o pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=auditing
SA=system:serviceaccount:auditing:auditor-sa
TOKDIR=/var/run/secrets/kubernetes.io/serviceaccount
# k16s_can SUBJECT VERB RESOURCE NAMESPACE [NAME] (server preamble) reads the RBAC objects.
can() { k16s_can "$SA" "$@"; }

S=$(kubectl -n $NS get serviceaccount auditor-sa -o json 2>/dev/null)
[[ -n "$S" ]] || S='{}'
if ! python3 -c '
import sys, json
assert json.loads(sys.argv[1]).get("automountServiceAccountToken") is False
' "$S" 2>/dev/null; then
  echo "FAIL: ServiceAccount auditor-sa in namespace auditing must exist with automountServiceAccountToken false"
  exit 1
fi

RB=$(kubectl -n $NS get rolebinding auditor-view -o json 2>/dev/null)
[[ -n "$RB" ]] || RB='{}'
if ! python3 -c '
import sys, json
b = json.loads(sys.argv[1]); r = b.get("roleRef") or {}
assert r.get("kind") == "ClusterRole" and r.get("name") == "view"
assert any(s.get("kind") == "ServiceAccount" and s.get("name") == "auditor-sa" and (s.get("namespace") or "auditing") == "auditing"
           for s in b.get("subjects") or [])
' "$RB" 2>/dev/null; then
  echo "FAIL: RoleBinding auditor-view in namespace auditing must bind ClusterRole view to ServiceAccount auditor-sa"
  exit 1
fi

if ! { can list pods $NS && can get deployments.apps $NS && can list configmaps $NS; }; then
  echo "FAIL: ServiceAccount auditor-sa cannot read (list pods, get deployments, list configmaps) in namespace auditing"
  exit 1
fi

CRB=$(kubectl get clusterrolebindings -o json 2>/dev/null)
[[ -n "$CRB" ]] || CRB='{"items":[]}'
if ! python3 -c '
import sys, json
for b in json.loads(sys.argv[1])["items"]:
    for s in b.get("subjects") or []:
        assert not (s.get("kind") == "ServiceAccount" and s.get("name") == "auditor-sa" and s.get("namespace") == "auditing")
' "$CRB" 2>/dev/null || can list pods default || can list pods "" || can create pods $NS || can delete pods $NS ||
   can get secrets $NS || can patch deployments.apps $NS; then
  echo "FAIL: auditor-sa must have read access only in namespace auditing: no ClusterRoleBinding, no write access, no access in other namespaces"
  exit 1
fi

D=$(kubectl -n $NS get deployment auditor -o json 2>/dev/null)
[[ -n "$D" ]] || D='{}'
P=$(kubectl -n $NS get pods -l app=auditor -o json 2>/dev/null)
[[ -n "$P" ]] || P='{"items":[]}'
if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status") or {}
t = d["spec"]["template"]["spec"]
assert (t.get("serviceAccountName") or t.get("serviceAccount")) == "auditor-sa"
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("replicas") == 1 and s.get("updatedReplicas") == 1 and s.get("readyReplicas") == 1
items = [p for p in json.loads(sys.argv[2])["items"] if not p["metadata"].get("deletionTimestamp")]
assert items and all(p["spec"].get("serviceAccountName") == "auditor-sa" for p in items)
' "$D" "$P" 2>/dev/null; then
  echo "FAIL: deployment auditor must use ServiceAccount auditor-sa and its new pod must be rolled out and ready"
  exit 1
fi

# The newest running pod that uses auditor-sa: no token volume in the spec and no token file in the container.
# A pod spec with automountServiceAccountToken true overrides the ServiceAccount and fails here.
POD=$(python3 -c '
import sys, json
items = [p for p in json.loads(sys.argv[1])["items"] if not p["metadata"].get("deletionTimestamp")
         and p["status"].get("phase") == "Running" and p["spec"].get("serviceAccountName") == "auditor-sa"]
items.sort(key=lambda p: p["metadata"]["creationTimestamp"])
if items:
    p = items[-1]
    mounts = [m.get("mountPath", "") for c in p["spec"]["containers"] for m in c.get("volumeMounts") or []]
    if not any(m.rstrip("/").startswith("/var/run/secrets/kubernetes.io") for m in mounts):
        print(p["metadata"]["name"])' "$P" 2>/dev/null)
TOK=""
if [[ -n "$POD" ]]; then
  TOK=$(timeout 15 kubectl -n $NS exec "$POD" -c auditor -- sh -c "if [ -e $TOKDIR/token ]; then echo TOKEN; else echo NOTOKEN; fi" 2>/dev/null)
fi
if [[ "$TOK" != "NOTOKEN" ]]; then
  echo "FAIL: the running auditor pod with ServiceAccount auditor-sa must have no API token mounted at $TOKDIR"
  exit 1
fi

echo "PASS: auditor runs as auditor-sa without a token, and auditor-sa can read only in namespace auditing"
