#!/usr/bin/env bash
set -eo pipefail
export KUBECONFIG=/etc/kubernetes/admin.conf

DEPLOY="web-aa"
PROFILE="k8s-no-proc-write"
CTR="web"

# Check deployment exists and is ready
READY=$(kubectl get deployment "$DEPLOY" -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
DESIRED=$(kubectl get deployment "$DEPLOY" -o jsonpath='{.spec.replicas}' 2>/dev/null)
if [[ "$READY" != "$DESIRED" || -z "$READY" ]]; then
  echo "FAIL: deployment $DEPLOY is not fully ready (${READY:-0}/$DESIRED replicas)"
  exit 1
fi

# Check AppArmor annotation or native field on the pod template
TMPL=$(kubectl get deployment "$DEPLOY" -o json | python3 -c "
import sys,json
d=json.load(sys.stdin)
import json as j
print(j.dumps(d['spec']['template']))
")

if ! python3 -c "
import sys,json
d=json.loads('''$TMPL'''.replace(\"'\",\"'\"))
" 2>/dev/null; then
  TMPL=$(kubectl get deployment "$DEPLOY" -o jsonpath='{.spec.template}' 2>/dev/null)
fi

DEPLOY_JSON=$(kubectl get deployment "$DEPLOY" -o json)

if ! python3 -c "
import sys,json
d=json.load(sys.stdin)
profile='$PROFILE'
ctr_name='$CTR'
tmpl=d['spec']['template']

# Check annotation
ann=tmpl.get('metadata',{}).get('annotations',{})
key='container.apparmor.security.beta.kubernetes.io/'+ctr_name
ann_match=(ann.get(key)=='localhost/'+profile)

# Check native securityContext on container
ctrs=tmpl.get('spec',{}).get('containers',[])
native_match=any(
  c.get('name')==ctr_name and
  c.get('securityContext',{}).get('appArmorProfile',{}).get('localhostProfile')==profile
  for c in ctrs
)

# Pod-level appArmorProfile also applies to container web (if web does not override it)
web=[c for c in ctrs if c.get('name')==ctr_name]
pod_aa=(tmpl.get('spec',{}).get('securityContext') or {}).get('appArmorProfile') or {}
pod_match=bool(web) and pod_aa.get('localhostProfile')==profile and \
  not (web[0].get('securityContext') or {}).get('appArmorProfile') and key not in ann

assert ann_match or native_match or pod_match, \
  f'AppArmor profile {profile} not found on container {ctr_name} in deployment template. ann={ann}, ctrs={[c.get(\"name\") for c in ctrs]}'
print('ok')
" <<< "$DEPLOY_JSON" 2>/dev/null | grep -q ok; then
  echo "FAIL: deployment $DEPLOY does not have AppArmor profile $PROFILE on container $CTR"
  exit 1
fi

if [[ ! -f /opt/cks-apparmor/web-aa.yaml ]]; then
  echo "FAIL: deployment manifest not saved to /opt/cks-apparmor/web-aa.yaml"
  exit 1
fi

# Rollout complete: all replicas are updated pods, no old pods left
if ! kubectl get deployment "$DEPLOY" -o json 2>/dev/null | python3 -c "
import sys,json
d=json.load(sys.stdin)
st=d.get('status',{}); r=d['spec'].get('replicas',1)
assert st.get('observedGeneration',0)>=d['metadata']['generation']
assert st.get('updatedReplicas',0)==r and st.get('availableReplicas',0)==r and st.get('replicas',0)==r
print('ok')
" 2>/dev/null | grep -q ok; then
  echo "FAIL: rollout of deployment $DEPLOY is not complete (old pods still run or new pods not available)"
  exit 1
fi

if ! k16s_saved_matches /opt/cks-apparmor/web-aa.yaml deployment "$DEPLOY" default; then
  echo "FAIL: /opt/cks-apparmor/web-aa.yaml does not match the live Deployment $DEPLOY"
  exit 1
fi

echo "PASS: deployment web-aa has AppArmor profile k8s-no-proc-write on container web; rollout complete"
