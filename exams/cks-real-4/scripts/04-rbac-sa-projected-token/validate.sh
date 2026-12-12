#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=monitoring
SA=system:serviceaccount:monitoring:scraper
# k16s_can SUBJECT VERB RESOURCE NAMESPACE [NAME] (server preamble) reads the RBAC objects.
can() { k16s_can "$SA" "$@"; }

if kubectl get clusterrolebindings -o jsonpath='{range .items[*]}{range .subjects[*]}{.kind}/{.namespace}/{.name}{"\n"}{end}{end}' 2>/dev/null | grep -qx 'ServiceAccount/monitoring/scraper' || can list pods default; then
  echo "FAIL: ServiceAccount monitoring/scraper is still a subject of a ClusterRoleBinding or has access outside namespace monitoring"
  exit 1
fi

if [[ "$(kubectl -n $NS get rolebinding scraper-rb -o jsonpath='{.roleRef.kind}/{.roleRef.name}/{.subjects[0].kind}/{.subjects[0].name}/{.subjects[0].namespace}' 2>/dev/null)" != "Role/scraper-role/ServiceAccount/scraper/monitoring" ]]; then
  echo "FAIL: RoleBinding scraper-rb in namespace monitoring must bind Role scraper-role to ServiceAccount scraper"
  exit 1
fi

if ! { can watch pods $NS && can list services $NS && can get configmaps $NS scrape-config && ! can get configmaps $NS alert-rules && ! can list configmaps $NS && ! can create pods $NS && ! can get secrets $NS; }; then
  echo "FAIL: scraper must get, list, watch pods and services and get only ConfigMap scrape-config in monitoring, nothing more"
  exit 1
fi

ROLE=$(kubectl -n $NS get role scraper-role -o json 2>/dev/null)
[[ -n "$ROLE" ]] || ROLE='{}'
if ! python3 -c '
import sys, json
want = {("", r, v, "") for r in ("pods", "services") for v in ("get", "list", "watch")} | {("", "configmaps", "get", "scrape-config")}
got = set()
for rule in json.loads(sys.argv[1]).get("rules") or []:
    names = rule.get("resourceNames") or [""]
    for g in rule.get("apiGroups") or []:
        for r in rule.get("resources") or []:
            for v in rule.get("verbs") or []:
                for n in names:
                    got.add((g, r, v, n))
assert got == want
' "$ROLE" 2>/dev/null; then
  echo "FAIL: Role scraper-role must allow only get, list, watch on pods and services, and get on ConfigMap scrape-config"
  exit 1
fi

P=$(kubectl -n $NS get pods -l app=scraper -o json 2>/dev/null)
[[ -n "$P" ]] || P='{"items":[]}'
if ! python3 -c '
import sys, json
items = [p for p in json.loads(sys.argv[1])["items"] if not p["metadata"].get("deletionTimestamp")]
assert items
for p in items:
    assert p["status"].get("phase") == "Running"
    s = p["spec"]
    assert not any(v["name"].startswith("kube-api-access-") for v in s.get("volumes") or [])
' "$P" 2>/dev/null; then
  echo "FAIL: running scraper pods still get the default ServiceAccount token (kube-api-access volume)"
  exit 1
fi

if ! python3 -c '
import sys, json
items = [p for p in json.loads(sys.argv[1])["items"] if not p["metadata"].get("deletionTimestamp")]
assert items
for p in items:
    assert p["status"].get("phase") == "Running"
    s = p["spec"]
    c = [c for c in s["containers"] if c["name"] == "scraper"][0]
    ok = False
    for v in s.get("volumes") or []:
        for src in (v.get("projected") or {}).get("sources") or []:
            t = src.get("serviceAccountToken")
            if not t or t.get("expirationSeconds") != 3600:
                continue
            for m in c.get("volumeMounts") or []:
                if m["name"] != v["name"]:
                    continue
                full = m["mountPath"].rstrip("/") + "/" + t["path"] if not m.get("subPath") else m["mountPath"]
                if full == "/var/run/secrets/scrape/token":
                    ok = True
    assert ok
' "$P" 2>/dev/null; then
  echo "FAIL: running scraper pods do not mount a ServiceAccount token with expirationSeconds 3600 at /var/run/secrets/scrape/token"
  exit 1
fi

echo "PASS: scraper has only the namespaced access it needs and uses a projected token with an expiry"
