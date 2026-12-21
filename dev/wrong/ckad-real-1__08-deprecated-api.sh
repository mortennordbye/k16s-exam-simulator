#!/usr/bin/env bash
# Wrong answer for ckad-real-1/08-deprecated-api: Ingress gets pathType ImplementationSpecific and
# the PodDisruptionBudget stays at policy/v1beta1 (so kubectl apply fails for it).
# Expected: the file check, the Ingress check and the PDB check fail; Deployment and CronJob pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
F=/opt/course/8/legacy.yaml
python3 - "$F" <<'PY'
import sys, yaml
f = sys.argv[1]
docs = [d for d in yaml.safe_load_all(open(f)) if d]
for d in docs:
    k = d["kind"]
    if k == "Deployment":
        d["apiVersion"] = "apps/v1"
        d["spec"]["selector"] = {"matchLabels": {"app": "legacy-web"}}
    elif k == "Ingress":
        d["apiVersion"] = "networking.k8s.io/v1"
        for r in d["spec"]["rules"]:
            for p in r["http"]["paths"]:
                b = p["backend"]
                p["pathType"] = "ImplementationSpecific"
                p["backend"] = {"service": {"name": b["serviceName"], "port": {"number": b["servicePort"]}}}
    elif k == "CronJob":
        d["apiVersion"] = "batch/v1"
yaml.safe_dump_all(docs, open(f, "w"), sort_keys=False)
PY
kubectl apply -f "$F"
kubectl -n legacy rollout status deployment legacy-web --timeout=120s
