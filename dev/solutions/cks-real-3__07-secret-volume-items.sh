#!/usr/bin/env bash
# Reference solution for cks-real-3/07-secret-volume-items
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n checkout get pod checkout-api -o json | python3 -c '
import sys, json
p = json.load(sys.stdin)
p.pop("status", None)
for k in ("uid", "resourceVersion", "creationTimestamp", "managedFields"):
    p["metadata"].pop(k, None)
s = p["spec"]
s["automountServiceAccountToken"] = False
s["volumes"] = [v for v in s.get("volumes", []) if not v["name"].startswith("kube-api-access-") and v["name"] != "gateway"]
s["volumes"].append({"name": "gateway", "secret": {"secretName": "gateway-creds",
                     "items": [{"key": "api-key", "path": "gateway.key", "mode": 0o400}]}})
c = s["containers"][0]
c.pop("env", None); c.pop("envFrom", None)
c["volumeMounts"] = [m for m in c.get("volumeMounts", []) if not m["name"].startswith("kube-api-access-") and m["name"] != "gateway"]
c["volumeMounts"].append({"name": "gateway", "mountPath": "/etc/checkout/creds", "readOnly": True})
json.dump(p, sys.stdout)' > /root/checkout-api.json
kubectl replace --force -f /root/checkout-api.json
kubectl -n checkout wait --for=condition=Ready pod/checkout-api --timeout=120s
kubectl -n checkout exec checkout-api -- ls -lL /etc/checkout/creds
kubectl -n checkout exec checkout-api -- cat /etc/checkout/creds/gateway.key; echo
