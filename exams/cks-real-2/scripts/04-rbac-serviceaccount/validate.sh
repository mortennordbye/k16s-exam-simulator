#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
SA=system:serviceaccount:ci:deployer
# k16s_can SUBJECT VERB RESOURCE NAMESPACE [NAME] (server preamble) reads the RBAC objects,
# so the answer does not depend on the API server's authorization mode.
can() { k16s_can "$SA" "$@"; }

if kubectl get clusterrolebindings -o jsonpath='{range .items[*]}{range .subjects[*]}{.kind}/{.namespace}/{.name}{"\n"}{end}{end}' 2>/dev/null | grep -qx 'ServiceAccount/ci/deployer' || can '*' '*' ''; then
  echo "FAIL: ServiceAccount ci/deployer is still a subject of a ClusterRoleBinding or still has cluster-admin access"
  exit 1
fi

if [[ "$(kubectl -n ci get rolebinding deployer-rb -o jsonpath='{.roleRef.kind}/{.roleRef.name}/{.subjects[0].kind}/{.subjects[0].name}/{.subjects[0].namespace}' 2>/dev/null)" != "Role/deployer-role/ServiceAccount/deployer/ci" ]]; then
  echo "FAIL: RoleBinding deployer-rb in namespace ci must bind Role deployer-role to ServiceAccount deployer"
  exit 1
fi

if ! { can create deployments.apps ci && can patch deployments.apps ci && can watch deployments.apps ci && ! can delete deployments.apps ci; }; then
  echo "FAIL: deployer must get, list, watch, create, update and patch deployments in ci, but not delete them"
  exit 1
fi

if ! { can list pods ci && ! can create pods ci && ! can get secrets ci && ! can list deployments.apps default; }; then
  echo "FAIL: deployer must only get and list pods in ci, with no access to secrets or other namespaces"
  exit 1
fi

if ! { can get deployments.apps ci && can list deployments.apps ci && can update deployments.apps ci; }; then
  echo "FAIL: deployer cannot get, list or update deployments in ci"
  exit 1
fi

if can deletecollection deployments.apps ci; then
  echo "FAIL: deployer can deletecollection deployments in ci: only get, list, watch, create, update and patch are allowed"
  exit 1
fi

if ! can get pods ci || can watch pods ci || can delete pods ci || can update pods ci || can patch pods ci || can create pods/exec ci; then
  echo "FAIL: deployer must get and list pods in ci, and nothing more on pods (no watch, delete, update, patch or exec)"
  exit 1
fi

if can get configmaps ci || can list services ci || can get serviceaccounts ci || can list roles.rbac.authorization.k8s.io ci; then
  echo "FAIL: deployer has access to other resources in ci (configmaps, services, serviceaccounts or roles)"
  exit 1
fi

if ! kubectl -n ci get role deployer-role -o json 2>/dev/null | python3 -c '
import sys, json
A = {"deployments": {"get", "list", "watch", "create", "update", "patch"}, "pods": {"get", "list"}}
rules = json.load(sys.stdin).get("rules") or []
assert rules
for r in rules:
    assert not r.get("nonResourceURLs")
    for res in r.get("resources") or []:
        assert res in A and set(r.get("verbs") or []) <= A[res]
' 2>/dev/null; then
  echo "FAIL: Role deployer-role must hold only the verbs get, list, watch, create, update, patch on deployments and get, list on pods"
  exit 1
fi

TPL=$(kubectl -n ci get deployment ci-runner -o jsonpath='{.spec.template.spec.automountServiceAccountToken}' 2>/dev/null)
SAAM=$(kubectl -n ci get sa deployer -o jsonpath='{.automountServiceAccountToken}' 2>/dev/null)
RUNNING=$(kubectl -n ci get pods -l app=ci-runner -o json 2>/dev/null | python3 -c '
import sys, json
items = [p for p in json.load(sys.stdin)["items"] if not p["metadata"].get("deletionTimestamp")]
ok = items and all(p["status"].get("phase") == "Running" and
     not any(v.get("projected") and any("serviceAccountToken" in s for s in v["projected"].get("sources", []))
             for v in p["spec"].get("volumes", [])) for p in items)
print("ok" if ok else "")' 2>/dev/null)
if [[ "$RUNNING" != "ok" ]] || [[ "$TPL" != "false" && ! ( -z "$TPL" && "$SAAM" == "false" ) ]]; then
  echo "FAIL: ci-runner pods must not mount a ServiceAccount token (automountServiceAccountToken false on the pod template or the ServiceAccount)"
  exit 1
fi

echo "PASS: deployer has only the namespaced permissions it needs and ci-runner pods have no token"
