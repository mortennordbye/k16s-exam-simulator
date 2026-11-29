#!/usr/bin/env bash
# Runs as root on controlplane. Sends real traffic between the pods on cilium-cp.
R() { ssh -o BatchMode=yes -o ConnectTimeout=5 cilium-cp "$@" 2>/dev/null; }
K="kubectl --kubeconfig /etc/kubernetes/admin.conf -n team-blue"
# probe <from-deployment> <url>: prints ok or blocked
probe() { if R "$K exec deploy/$1 -- wget -qO- -T 3 $2 >/dev/null"; then echo ok; else echo blocked; fi; }
cnp() { R "$K get ciliumnetworkpolicy $1 -o yaml"; }
# An address outside cluster cilium: the main VM (controlplane, nginx on port 80).
WORLD="http://$(ip route get 8.8.8.8 | grep -oP 'src \K\S+')"

if ! cnp backend-ingress | grep -qE "port: \"?80\"?" || [[ "$(probe other backend)" != blocked ]]; then
  echo "FAIL: CiliumNetworkPolicy backend-ingress (TCP 80 from app=frontend only) is missing, or pods of other still reach backend"
  exit 1
fi

if [[ "$(probe frontend backend)" != ok ]]; then
  echo "FAIL: pods of frontend cannot reach backend on port 80"
  exit 1
fi

if ! cnp backend-deny-database | grep -q egressDeny || [[ "$(probe backend database)" != blocked ]]; then
  echo "FAIL: CiliumNetworkPolicy backend-deny-database (egressDeny) is missing, or backend still reaches database"
  exit 1
fi

if [[ "$(probe backend other)" != ok || "$(probe other database)" != ok ]]; then
  echo "FAIL: other traffic is blocked too: backend must still reach other, and other must reach database"
  exit 1
fi

if ! cnp frontend-deny-world | grep -q world || [[ "$(probe frontend "$WORLD")" != blocked ]]; then
  echo "FAIL: CiliumNetworkPolicy frontend-deny-world (egressDeny to entity world) is missing, or frontend still reaches addresses outside the cluster"
  exit 1
fi

if [[ "$(probe frontend database)" != ok || "$(probe other "$WORLD")" != ok ]]; then
  echo "FAIL: other traffic is blocked too: frontend must still reach database, and other must reach addresses outside the cluster"
  exit 1
fi

# cnpy <name> '<python asserts>': S = spec of the CiliumNetworkPolicy, app(sel) = the
# app label a selector requires (a "k8s:" or "any:" key prefix is the same).
cnpy() { R "$K get ciliumnetworkpolicy $1 -o json" | python3 -c '
import sys, json
S = json.load(sys.stdin).get("spec") or {}
def app(sel):
    sel = sel or {}
    ml = {k.split(":", 1)[-1] if k.startswith(("k8s:", "any:")) else k: v for k, v in (sel.get("matchLabels") or {}).items()}
    me = [e for e in sel.get("matchExpressions") or []]
    if me or set(ml) != {"app"}:
        return None
    return ml["app"]
'"$2" >/dev/null 2>&1; }

if ! cnpy backend-ingress 'assert app(S.get("endpointSelector")) == "backend"' ||
   ! cnpy backend-deny-database 'assert app(S.get("endpointSelector")) == "backend"' ||
   ! cnpy frontend-deny-world 'assert app(S.get("endpointSelector")) == "frontend"'; then
  echo "FAIL: the endpointSelector must be exactly app=backend (backend-ingress, backend-deny-database) or app=frontend (frontend-deny-world)"
  exit 1
fi

if ! cnpy backend-ingress '
rules = S.get("ingress") or []
assert rules and not S.get("ingressDeny")
for r in rules:
    assert set(r) <= {"fromEndpoints", "toPorts"}
    assert r.get("fromEndpoints") and all(app(e) == "frontend" for e in r["fromEndpoints"])
    tp = r.get("toPorts") or []
    assert tp and all(not t.get("rules") and t.get("ports") for t in tp)
    assert all(str(p.get("port")) == "80" and p.get("protocol") == "TCP" and not p.get("endPort") for t in tp for p in t["ports"])'; then
  echo "FAIL: backend-ingress must allow ingress only from endpoints app=frontend and only on TCP port 80 (every ingress rule with fromEndpoints app=frontend and toPorts TCP 80)"
  exit 1
fi

echo "PASS: CiliumNetworkPolicies allow frontend to backend on port 80, deny backend to database and frontend to world"
