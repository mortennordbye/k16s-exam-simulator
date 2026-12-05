#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
NS=marketplace
F=/opt/cks-trivy/critical-deployments.txt
reps() { kubectl -n $NS get deployment "$1" -o jsonpath='{.spec.replicas}' 2>/dev/null; }
imgs() { kubectl -n $NS get deployment "$1" -o jsonpath='{.spec.template.spec.containers[*].image}' 2>/dev/null; }

if [[ "$(reps gateway)" != "0" || "$(imgs gateway)" != "nginx:1.14.0" ]]; then
  echo "FAIL: deployment gateway (nginx:1.14.0 has CRITICAL findings) must exist, keep its image and be scaled to 0 replicas"
  exit 1
fi

if [[ "$(reps catalog-ui)" != "0" || "$(imgs catalog-ui)" != "httpd:2.4.39" ]]; then
  echo "FAIL: deployment catalog-ui (httpd:2.4.39 has CRITICAL findings) must exist, keep its image and be scaled to 0 replicas"
  exit 1
fi

if [[ "$(reps checkout)" != "0" || "$(imgs checkout)" != "busybox:1.37 redis:5.0.0" ]]; then
  echo "FAIL: deployment checkout (its second container image redis:5.0.0 has CRITICAL findings) must exist, keep its images and be scaled to 0 replicas"
  exit 1
fi

if [[ "$(tr -d '\r' < "$F" 2>/dev/null | sed -e 's/[[:space:]]*$//' -e '/^$/d')" != $'catalog-ui\ncheckout\ngateway' ]]; then
  echo "FAIL: $F must list catalog-ui, checkout and gateway, one name per line, sorted"
  exit 1
fi

if [[ "$(reps ledger)" != "1" || "$(imgs ledger)" != "registry.k8s.io/pause:3.10" ||
      "$(reps reports)" != "1" || "$(imgs reports)" != "busybox:1.37" ]]; then
  echo "FAIL: deployments ledger and reports have no CRITICAL findings and must stay unchanged with 1 replica"
  exit 1
fi

echo "PASS: deployments with CRITICAL image findings are scaled to 0 and listed in $F"
