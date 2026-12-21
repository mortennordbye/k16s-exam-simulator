#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=health

D=$(kubectl -n $NS get deployment status-page -o json 2>/dev/null)
# Python: the container "web" of the Deployment. Port 80 may be given as the number or the port name "http".
WEB_PY='
import sys, json
d = json.loads(sys.argv[1])
c = [c for c in d["spec"]["template"]["spec"]["containers"] if c["name"] == "web"][0]
def port_ok(p):
    return p in (80, "80", "http")
'

if ! python3 -c "$WEB_PY"'
r = c["readinessProbe"]
assert r["httpGet"]["path"] == "/healthz" and port_ok(r["httpGet"]["port"])
assert r.get("periodSeconds") == 5
' "$D" 2>/dev/null; then
  echo "FAIL: container web needs a readiness probe httpGet path /healthz port 80 with periodSeconds 5"
  exit 1
fi

if ! python3 -c "$WEB_PY"'
l = c["livenessProbe"]
assert "tcpSocket" in l and port_ok(l["tcpSocket"]["port"])
assert l.get("initialDelaySeconds") == 10
' "$D" 2>/dev/null; then
  echo "FAIL: container web needs a liveness probe tcpSocket port 80 with initialDelaySeconds 10"
  exit 1
fi

if ! python3 -c '
import sys, json
d = json.loads(sys.argv[1]); s = d.get("status", {})
assert d["spec"]["replicas"] == 2
assert s.get("observedGeneration", 0) >= d["metadata"]["generation"]
assert s.get("readyReplicas") == 2 and s.get("updatedReplicas") == 2 and s.get("replicas") == 2
' "$D" 2>/dev/null; then
  echo "FAIL: deployment status-page must run 2 ready, up-to-date pods"
  exit 1
fi

EPS=$(kubectl -n $NS get endpointslices -l kubernetes.io/service-name=status-page -o json 2>/dev/null)
CIP=$(kubectl -n $NS get service status-page -o jsonpath='{.spec.clusterIP}' 2>/dev/null)
CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://${CIP:-0.0.0.0}/healthz" 2>/dev/null)
if ! python3 -c '
import sys, json
ready = 0
for es in json.loads(sys.argv[1])["items"]:
    for e in es.get("endpoints") or []:
        if (e.get("conditions") or {}).get("ready"):
            ready += 1
assert ready == 2
assert sys.argv[2] == "200"
' "$EPS" "$CODE" 2>/dev/null; then
  echo "FAIL: service status-page must have 2 ready endpoints and answer 200 on /healthz"
  exit 1
fi

# Guard: the image stays the same.
if ! python3 -c "$WEB_PY"'
assert c["image"] == "nginx:1.27-alpine"
' "$D" 2>/dev/null; then
  echo "FAIL: container web must keep the image nginx:1.27-alpine"
  exit 1
fi

echo "PASS: status-page has the right readiness and liveness probes and 2 ready endpoints"
