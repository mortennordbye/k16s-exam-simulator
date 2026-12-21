#!/usr/bin/env bash
set -o pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=netpol-tiers

ip() { kubectl -n $NS get pod "$1" -o jsonpath='{.status.podIP}' 2>/dev/null; }
# reach FROM TO: prints "ok" when pod FROM gets the nginx page of pod TO on port 80.
reach() {
  local to out
  to=$(ip "$2")
  [[ -n "$to" ]] || return 0
  out=$(timeout 10 kubectl -n $NS exec "$1" -- wget -qO- -T 3 "http://$to/" 2>/dev/null)
  grep -qi 'welcome to nginx' <<< "$out" && echo ok
}

FB=$(reach frontend backend)
if [[ "$FB" != "ok" ]]; then
  echo "FAIL: pod frontend cannot reach pod backend on port 80"
  exit 1
fi

BD=$(reach backend db)
if [[ "$BD" != "ok" ]]; then
  echo "FAIL: pod backend cannot reach pod db on port 80"
  exit 1
fi

# Only counts when db answers backend: a db that nobody can reach is not the goal.
FD=$(reach frontend db)
if [[ "$BD" != "ok" || "$FD" == "ok" ]]; then
  echo "FAIL: pod frontend must not reach pod db (while backend can reach db)"
  exit 1
fi

WANT=$(cat /var/lib/k16s-ckad/17-netpol.sha256 2>/dev/null)
GOT=$(kubectl -n $NS get networkpolicies -o json 2>/dev/null | python3 -c '
import sys, json, hashlib
items = sorted((p["metadata"]["name"], p["spec"]) for p in json.load(sys.stdin)["items"])
print(hashlib.sha256(json.dumps(items, sort_keys=True).encode()).hexdigest())' 2>/dev/null)
if [[ -z "$WANT" || "$GOT" != "$WANT" ]]; then
  echo "FAIL: the NetworkPolicies in namespace netpol-tiers must not change, and no new one may be added"
  exit 1
fi

echo "PASS: frontend reaches backend, backend reaches db, frontend cannot reach db, policies unchanged"
