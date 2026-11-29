#!/usr/bin/env bash
# Wrong answer for cks-real-2/08-secret-volume: saves the token as base64 without decoding it
export KUBECONFIG=/etc/kubernetes/admin.conf
kubectl -n orders get pod app -o json | python3 -c '
import sys, json
p = json.load(sys.stdin)
p.pop("status", None)
for k in ("uid", "resourceVersion", "creationTimestamp", "managedFields"):
    p["metadata"].pop(k, None)
c = p["spec"]["containers"][0]
c.pop("env", None); c.pop("envFrom", None)
c["volumeMounts"] = [m for m in c.get("volumeMounts", []) if m["name"] != "db-secret"] + [
    {"name": "db-secret", "mountPath": "/etc/db-secret", "readOnly": True}]
p["spec"]["volumes"] = [v for v in p["spec"].get("volumes", []) if v["name"] != "db-secret"] + [
    {"name": "db-secret", "secret": {"secretName": "db-secret"}}]
json.dump(p, sys.stdout)' > /root/app.json
kubectl replace --force -f /root/app.json
kubectl -n orders wait --for=condition=Ready pod/app --timeout=120s
kubectl -n orders exec app -- cat /etc/db-secret/password; echo
mkdir -p /opt/cks-secrets
kubectl -n orders get secret legacy-token -o jsonpath='{.data.token}' > /opt/cks-secrets/legacy-token.txt
cat /opt/cks-secrets/legacy-token.txt
