#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
SA=system:serviceaccount:billing:report-exporter
can() { [[ "$(kubectl auth can-i "$@" 2>/dev/null)" == "yes" ]]; }

if ! kubectl -n billing get role stripe-key-reader -o json 2>/dev/null | python3 -c '
import sys, json
rules = json.load(sys.stdin).get("rules") or []
assert rules
for r in rules:
    assert not r.get("nonResourceURLs")
    assert set(r.get("apiGroups") or []) == {""}
    assert set(r.get("resources") or []) == {"secrets"}
    assert set(r.get("verbs") or []) == {"get"}
    assert r.get("resourceNames") == ["stripe-api-key"]
' 2>/dev/null; then
  echo "FAIL: Role stripe-key-reader in namespace billing must allow only get on secret stripe-api-key"
  exit 1
fi

RB=$(kubectl -n billing get rolebinding stripe-key-reader -o json 2>/dev/null)
[[ -n "$RB" ]] || RB="{}"
if ! python3 -c '
import sys, json
b = json.loads(sys.argv[1])
assert b["roleRef"]["kind"] == "Role" and b["roleRef"]["name"] == "stripe-key-reader"
assert any(s.get("kind") == "ServiceAccount" and s.get("name") == "report-exporter" and s.get("namespace", "billing") == "billing" for s in b.get("subjects") or [])
' "$RB" 2>/dev/null || ! can get secrets/stripe-api-key -n billing --as=$SA; then
  echo "FAIL: RoleBinding stripe-key-reader must bind Role stripe-key-reader to ServiceAccount report-exporter, which must be able to get secret stripe-api-key"
  exit 1
fi

if can list secrets -n billing --as=$SA || can watch secrets -n billing --as=$SA || can get secrets/ledger-db-password -n billing --as=$SA || can get secrets/smtp-relay -n billing --as=$SA; then
  echo "FAIL: report-exporter can still list, watch or get other secrets in namespace billing"
  exit 1
fi

if can get secrets -n kube-system --as=$SA || can list secrets -A --as=$SA || can get secrets/stripe-api-key -n default --as=$SA; then
  echo "FAIL: report-exporter can still read secrets outside namespace billing"
  exit 1
fi

CR=$(kubectl get clusterrole secret-reader -o json 2>/dev/null)
[[ -n "$CR" ]] || CR="{}"
if ! python3 -c '
import sys, json
r = json.loads(sys.argv[1])["rules"]
assert len(r) == 1 and r[0].get("apiGroups") == [""] and r[0].get("resources") == ["secrets"]
assert sorted(r[0].get("verbs") or []) == ["get", "list", "watch"] and not r[0].get("resourceNames")
' "$CR" 2>/dev/null || ! can list secrets -A --as=audit-bot || ! can watch secrets -n billing --as=audit-bot; then
  echo "FAIL: ClusterRole secret-reader was changed or user audit-bot lost its cluster-wide read access to secrets"
  exit 1
fi

echo "PASS: report-exporter can only get secret stripe-api-key in billing; secret-reader and audit-bot are unchanged"
