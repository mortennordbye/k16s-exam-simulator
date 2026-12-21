#!/usr/bin/env bash
# Wrong answer for ckad-real-2/11-deprecated-cronjob-hpa: the CronJob is right, but the HPA is
# rewritten to autoscaling/v1 with targetCPUUtilizationPercentage 70. The live HPA gets the same values,
# but the file does not use the newest stable version.
# Expected: checks 1 (file versions) and 3 (HPA applied from the file) fail; 2 and 4 pass.
export KUBECONFIG=/etc/kubernetes/admin.conf
F=/opt/course/11/archive.yaml
python3 - "$F" <<'PY'
import sys, yaml
f = sys.argv[1]
docs = [d for d in yaml.safe_load_all(open(f)) if d]
for d in docs:
    if d["kind"] == "CronJob":
        d["apiVersion"] = "batch/v1"
    elif d["kind"] == "HorizontalPodAutoscaler":
        d["apiVersion"] = "autoscaling/v1"
        s = d["spec"]
        s["targetCPUUtilizationPercentage"] = s.pop("metrics")[0]["resource"]["target"]["averageUtilization"]
yaml.safe_dump_all(docs, open(f, "w"), sort_keys=False)
PY
kubectl apply -f "$F"
kubectl -n archive get cronjob,hpa,deploy
