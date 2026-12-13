#!/usr/bin/env bash
export KUBECONFIG=/etc/kubernetes/admin.conf
F=/opt/course/kube-bench/master.txt
args() { ps -ewwo args | grep -E "^$1 " | head -1; }
has() { [[ " $(args "$1") " == *" $2 "* ]]; }
ready() { [[ "$(kubectl -n kube-system get pod "$1-controlplane" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)" == "True" ]]; }

# Other tasks restart the kube-apiserver. The scheduler and controller-manager then lose
# their lease and restart, and are not Ready for some seconds. Wait for them (bounded,
# under the 60 s grading limit) so a correct fix does not fail on that restart.
for _ in $(seq 1 40); do
  ready kube-controller-manager && ready kube-scheduler \
    && [[ -n "$(args kube-controller-manager)" && -n "$(args kube-scheduler)" ]] && break
  sleep 1
done

if [[ ! -s "$F" ]] || ! grep -qE '^\[(PASS|FAIL|WARN)\] 1\.3\.2 ' "$F" || ! grep -qE '^\[(PASS|FAIL|WARN)\] 1\.3\.7 ' "$F" || ! grep -qE '^\[(PASS|FAIL|WARN)\] 1\.4\.2 ' "$F"; then
  echo "FAIL: $F is missing or does not hold the full kube-bench master output (checks 1.3.2, 1.3.7, 1.4.2)"
  exit 1
fi

if ! has kube-controller-manager --profiling=false || ! ready kube-controller-manager; then
  echo "FAIL: 1.3.2: the running kube-controller-manager does not use --profiling=false, or its pod is not Ready"
  exit 1
fi

if ! has kube-controller-manager --bind-address=127.0.0.1 || has kube-controller-manager --bind-address=0.0.0.0 || ! ready kube-controller-manager; then
  echo "FAIL: 1.3.7: the running kube-controller-manager does not use --bind-address=127.0.0.1, or its pod is not Ready"
  exit 1
fi

if ! has kube-scheduler --bind-address=127.0.0.1 || has kube-scheduler --bind-address=0.0.0.0 || ! ready kube-scheduler; then
  echo "FAIL: 1.4.2: the running kube-scheduler does not use --bind-address=127.0.0.1, or its pod is not Ready"
  exit 1
fi

echo "PASS: kube-bench output saved; 1.3.2, 1.3.7 and 1.4.2 are fixed"
