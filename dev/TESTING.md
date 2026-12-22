# CKS bank: test results

Lab: Lima VM `k16s` (controlplane, Ubuntu 24.04 arm64, kubeadm v1.37.2, containerd 2.4.2, Calico),
workers node01/node02 (Incus LXC). Tested on 2026-11-21.

Method per task: setup.sh twice (idempotent), validate.sh must fail, run the reference solution in
`dev/solutions/<id>.sh`, validate.sh must pass, then one partial solution must give some FAIL lines,
not all. validate.sh ran through a local copy of the server wrapper (exit 1 counts a failed check and
the script goes on). Every kube-apiserver change was reverted from a backup kept outside
`/etc/kubernetes/manifests` (`/root/k16s-backup/kube-apiserver.yaml.orig`, restored file is identical).

| Task | Checks | Setup (x2) | Fails before | Passes after | Partial | Notes |
|---|---|---|---|---|---|---|
| b01-audit-policy | 6 | OK | 6/6 fail | OK | 2/6 fail (catch-all Metadata, no maxage) | Checks read the real audit log after probe requests. Setup restarts the apiserver only when audit flags are left from an earlier run (about 47 s). |
| b02-encryption-at-rest | 5 | OK | 5/5 fail | OK | 2/5 fail (secrets not rewritten) | Checks read etcd with etcdctl. Setup cannot undo encryption: after a solved run, new secrets are already encrypted. Test cleanup: identity first, rewrite all secrets, remove flag. |
| b03-image-policy-webhook | 6 | OK | 5/6 fail | OK | 3/6 fail (kubeconfig server not fixed) | Setup runs a small HTTPS review backend (systemd `k16s-image-bouncer`, 127.0.0.1:8443). It denies `latest` only in namespace team-red, so other tasks keep working. While defaultAllow is false and the backend is down, no pod can be created in the whole cluster. |
| b04-trivy-critical | 4 | OK | 3/4 fail | OK | 3/4 fail | nginx:1.14.0, redis:5.0.0, httpd:2.4.39 have CRITICAL findings; pause:3.10 and busybox:1.37 have none (trivy 0.76.2). |
| b05-sbom-spdx | 4 | OK | 3/4 fail | OK | 2/4 fail | bom 0.8.0 and trivy spdx-json both pass. busybox 1.36.1-r15 is only in alpine:3.19.1. |
| b06-static-analysis | 6 | OK | 5/6 fail | OK | 3/6 fail | kubesec 2.15.0 runs on the file and on the live pod. |
| b07-runtimeclass-gvisor | 5 | OK | 5/5 fail | OK | 4/5 fail (RuntimeClass only) | gVisor works on the controlplane VM (runsc release-20261116, arm64). dmesg shows gVisor. Workers (LXC) have no runsc: pods are pinned to controlplane. |
| b08-psa-restricted | 5 | OK | 4/5 fail | OK | 3/5 fail (enforce label only) | Pod check evaluates the restricted rules on the running pods. |
| b09-rbac-serviceaccount | 5 | OK | 5/5 fail | OK | 3/5 fail (Role with delete, no pods rule) | Uses `k16s_can` (RBAC evaluated from the objects, not `kubectl auth can-i`). |
| b10-secret-volume | 5 | OK | 4/5 fail | OK | 3/5 fail (token file only) | |
| b11-ingress-tls | 5 | OK | 5/5 fail | OK | 2/5 fail (no tls block, no class) | No ingress controller needed. |
| b12-immutable-container | 4 | OK | 3/4 fail | OK | 3/4 fail (readOnly without emptyDirs: CrashLoop) | |
| b13-verify-binaries | 3 | OK | 2/3 fail | OK | 1/3 fail | Offline. Real kubectl/kubelet/kubeadm copies plus two stand-in files. |
| b14-falco-find-pod | 3 | OK | 2/3 fail | OK | 1/3 fail | Falco 0.45.2 modern_ebpf works on kernel 6.8 arm64 (tracepoint warnings for open/creat are normal on arm64). Alerts carry k8s_pod_name and k8s_ns_name. |
| b15-falco-rule-output | 4 | OK | 3/4 fail | OK | 2/4 fail (file output only) | Setup resets /etc/falco to a copy taken on first run. |
| b16-apiserver-anon-noderestriction | 6 | OK | 5/6 fail | OK | 2/6 fail (NodeRestriction + --anonymous-auth=false) | Setup always restarts the apiserver (removes NodeRestriction), about 45 s. Uses AuthenticationConfiguration with anonymous conditions for /livez, /readyz, /healthz. |

## Limits and findings

- `--anonymous-auth=false` breaks the kubeadm probes: /livez and /readyz answer 401, the pod stays not ready
  and the startup probe restarts the apiserver after a few minutes. b16 uses an AuthenticationConfiguration instead.
  The existing task `cks3/04-cis-apiserver-anon` asks for `--anonymous-auth=false`: it is not used in the mocks.
- Every apiserver restart makes kube-controller-manager and kube-scheduler lose their lease and restart, with a
  growing CrashLoop back-off after many restarts. Until they are back, new namespaces get no default
  ServiceAccount and Deployments get no pods. In the mocks b16 is the last task, so its setup runs last.
- Setup time: all setups take 0 to 3 s, except b16 (about 45 s) and a rerun of b01/b03 after a solved run
  (up to about 50 s, waiting for the apiserver). The server allows 120 s.
- `cks3/07-cis-etcd-cert-auth` setup edits the etcd manifest (etcd and apiserver restart): not used in the mocks.
- Copied `cks3/01-cis-kube-bench-master` (cks-real-1/02): the original counts `^FAIL` lines, but kube-bench
  0.16.0 prints `[FAIL]`. Fixed in the copy only (hint and check). Tested pass and partial.
- Copied `cks3/11-netpol-multi` (cks-real-2/01): a FAIL inside a loop made the count 7/6. Unrolled in the copy.
- Tools: `provision/profiles/cks.sh` installs trivy 0.76.2 (+ DB in /var/lib/trivy), kube-bench 0.16.0,
  bom 0.8.0, kubesec 2.15.0, kube-linter 0.8.3, Falco 0.45.2 (service `falco`, not enabled; tasks start it),
  gVisor 20261116 (runsc + containerd handler `runsc`). Run twice in the VM: second run skips everything.
- Mock 3 task 15 (`cks-real-3/15-apiserver-authz-mode`) leaves the kube-apiserver with
  `--authorization-mode=AlwaysAllow` and without NodeRestriction until the candidate solves it. Then every
  request is allowed and `kubectl auth can-i` says `yes` to everything. Other setups do not undo this (no extra
  apiserver restarts). The reset is `make rebuild` before the next mock. The RBAC graders (real-1/04, real-2/04,
  real-3/03, b09) do not use `kubectl auth can-i`: they use `k16s_can` from the grader preamble in
  `server/grading.go`, which evaluates the Roles, ClusterRoles and bindings itself.
- Encryption at rest left by Mock 3 task 06 (or a solved real-1/09, b02): the setup of real-1/09 and b02 points
  the kube-apiserver at `/etc/kubernetes/enc-reset/identity-first.yaml` (identity first, all old keys after it),
  writes all secrets again as plain text and removes `/etc/kubernetes/enc/encryption.yaml`. One apiserver restart.

## Mock exam smoke test

All setup.sh of cks-real-1, -2, -3 ran in task order on one cluster: all rc=0. After that every validate.sh
failed (no task passes before work).

## Review fixes

Source: `plans/02-task-review.md`. Tested on 2026-11-21 on a fresh lab cluster (v1.37.2). Method per task:
setup.sh twice, wait 20 s, validate.sh (wrapped like the server) must fail, run the reference solution,
validate.sh must pass, then setup again plus one wrong but tempting answer: at least one check must fail.
Static pod manifests were backed up to `/root/k16s-review/backup/` in the VM and restored (cmp identical).
The cluster was healthy after the tests (all nodes Ready, control plane pods 1/1, /readyz ok).

| Task | Change | After setup | Solution | Wrong answer (result) |
|---|---|---|---|---|
| real-1/01-netpol-microseg | check podSelector {} of deny-all-ingress | 9/9 fail | pass | deny-all selects role=worker: 1 fail |
| real-1/02-cis-kube-bench-master | new task: fix 1.3.2 and 1.4.1 (profiling of controller-manager and scheduler), checks the running process and pod Ready; weight 5 | 4/4 fail | pass | scheduler not fixed: 1 fail |
| real-1/05-pki-csr | key check; CSR API flow (approve, save alice.crt) | 8/8 fail | pass | CSR from other key: 3 fail; openssl only: 2 fail |
| real-1/06-apparmor-load | test command with 2>&1; container name deny-etc; live write test | 5/5 fail | pass | old command: 1 fail; no profile + hand-made file: 2 fail |
| real-1/07-seccomp-deploy | busywork step removed; rollout folded into the type check; weight 3 | 1/1 fail | pass | seccomp on container level: 1 fail |
| b09 + real-1/04, real-2/04, real-3/03 rbac | accepts removing the CRB subject and automount false on the SA; setup resets the SA field | 5/5 fail | pass (all 4 copies) | alt answer (CRB subject removed, SA automount false): pass; CRB deleted only: 4 fail; SA field without pod restart: 1 fail |
| real-2/01-netpol-multi | DNS to CoreDNS in kube-system on UDP+TCP 53; policyTypes check; saved file must hold the policy | 8/8 fail | pass | old same-namespace DNS rule: 1 fail |
| real-2/02-netpol-ssh | per-rule port + ipBlock; podSelector {} | 3/3 fail | pass | port and ipBlock in two rules: 1 fail; app=sshd selector: 1 fail |
| real-2/05-cis-apiserver-profiling | CIS 1.2.15; checks the running kube-apiserver (ps args) and /readyz; busywork step removed | 1/1 fail | pass | flag only in a copy of the manifest: 1 fail |
| real-2/06-aa-deny-tmp (was 07-aa-read-hosts) | rework: load given profile file, profile name differs from file name, live /tmp write test; busywork step removed | 3/3 fail | pass | file name used as profile name: 2 fail |
| real-2/07-seccomp-mkdir | copy step removed; exact localhostProfile; live mkdir test | 5/5 fail | pass | only mkdir blocked (arm64 uses mkdirat): 2 fail |
| real-3/01-netpol-https-egress | deny-all-egress content; podSelector app=client; DNS to kube-system UDP+TCP 53 | 6/6 fail | pass | allow-all rule in deny policy + DNS UDP only: 2 fail |
| real-3/04-hardened-pod | container name app and image checked | 4/4 fail | pass | seccomp on container level: 1 fail |
| real-3/05-seccomp-mount | copy step removed; exact profile; rollout complete folded into the check | 3/4 fail | pass | patch without profile file (old pod runs): 3 fail incl. rollout |

Guards (no script change, the server now counts a broken guard as a lost item), wrong answer tested on the real-1 copy:
trivy delete all pods (FAIL@4), verify-binaries `rm *` (FAIL@3), sbom delete all deployments (FAIL@4),
falco scale all to 0 (FAIL@2), immutable readOnly without emptyDirs (FAIL@1, 3, 4).

Dropped: real-2/05-pki-csr-san, real-3/02-netpol-metadata, real-3/05-pki-cert-key-match. Later tasks renumbered.
New weights: real-2 (sum 98) CS 18, CH 10, SH 10, MV 20, SC 20, MR 20; real-3 (sum 98) CS 13, CH 15, SH 10, MV 20,
SC 20, MR 20; real-1 stays 98. real-2 Cluster Hardening has only the RBAC task (weight 10): a second Cluster
Hardening task for real-2 and a Cluster Setup task for real-3 go to the backlog.

Findings:
- The lab kube-bench 0.16.0 maps v1.37 to `cis-1.12` (not cis-2.0). The IDs 1.2.15, 1.3.2 and 1.4.1 are correct there.
- `10.10.0.0/16` is the worker node range (node01/node02 have 10.10.0.11/12), not the pod CIDR. real-3/01 now says "internal range".
- The server wrapper keeps `set -o pipefail`: a check like `kubectl exec ... | grep -q` fails when kubectl exits non-zero. New checks capture output first.
- Mock-only solutions: `dev/solutions/<profile>__<id>.sh` (13 files).

## Exam environment (plan 03)

Source: `plans/03-exam-env-match.md`. Tested on 2026-11-21. Lab: main VM `k16s` (controlplane v1.37.2, Calico,
node01/node02 LXC) and second VM `k16s-cilium` (host `cilium-cp`, kubeadm v1.36.6, Cilium 1.20.5 with WireGuard,
cilium CLI v0.20.3), both on the Lima user-v2 network (vz driver). Setup and check scripts run as root on controlplane
and reach cilium-cp with `ssh cilium-cp`.

Network: user-v2 gives one NIC per VM on 192.168.104.0/24. VM to VM traffic works on vz. The IPs stayed the same after
`make stop` and `make up` (Lima keeps the lease per MAC address in `~/.lima/_networks/user-v2/leases.json`).

New tasks (method as in "Review fixes": setup twice, wait 20 s, check must fail, reference solution, check must pass,
then setup again and one tempting wrong answer):

| Task | Checks | Setup (1st / 2nd) | After setup | Solution | Wrong answer (result) | Notes |
|---|---|---|---|---|---|---|
| b17-kubeadm-upgrade | 7 | 3 s / 3 s | 5/7 fail | pass (about 4 min) | kubeadm and control plane upgraded, node drained, kubelet and kubectl not upgraded, no uncordon: 4 fail (3, 4, 5, 7) | `kubeadm upgrade apply` takes about 4 min (image pulls). Repeat on a cluster at v1.37: setup prints "make rebuild-cilium", only check 7 (nodes.txt) fails, so only that item gives points. `make rebuild-cilium` takes about 160 s. |
| b18-cilium-netpol | 6 | 6 s / 1 s | 3/6 fail | pass on v1.36 and on v1.37 | policies with only egressDeny (no allow): 3 guard checks fail (2, 4, 6) | In Cilium 1.20 a policy with only deny rules puts the pod into default deny for that direction. The solution uses `egress: [{toEntities: [all]}]` in one policy and `enableDefaultDeny: {egress: false}` in the other; both work. The "world" target is the main VM (nginx on port 80). |
| b19-cilium-encryption | 4 | 14 s / 1 s | 3/4 fail | pass on v1.36 and on v1.37 | ConfigMap edited by hand, agent not restarted, hand-written file: check 2 fails | Found and fixed: `cilium upgrade --reuse-values` does not undo a hand edit of `cilium-config` when the Helm values do not change. Setup now also patches the ConfigMap. One node: WireGuard shows 0 peers. |

Node-level tasks (item 4): every AppArmor, seccomp, Falco and gVisor task in the mocks and the bank runs its pods on
`controlplane` (VM kernel). Changed: real-1/07 pins its deployment to controlplane; real-1/06, real-1/07, real-2/07
and real-3/04 check the node in their existing pod check. Wrong answer "pod on node01/node02": real-1/06 3 fail,
real-2/07 2 fail, real-3/04 1 fail. Falco and gVisor tasks were already pinned.

Exam host flow (item 3), checked as candidate: the web terminal and the desktop terminal open on `base`
(`kubectl` prints a hint, no `k`, no KUBECONFIG). `ssh controlplane` and `ssh cilium-cp` give kubectl, `k`,
completion, yq and `sudo -i` (root has `k` too). `ssh node01` / `ssh node02` work (root).

Mocks after the swap (each from a clean `make rebuild` of both VMs, real exam mode over the API, all reference
solutions in task order with a wait for the apiserver after each, End Exam, wait for graded_at):

| Mock | Tasks | Setup of all tasks | Run | Score | Swap |
|---|---|---|---|---|---|
| cks-real-1 | 17 | 71 s, none failed | 12 min | 98/98 | 08-cilium-encryption (6) replaces 08-psa-restricted |
| cks-real-2 | 16 | 10 s, none failed | 14 min | 98/98 | 15-kubeadm-upgrade (7) replaces 15-immutable-container |
| cks-real-3 | 15 | 61 s, none failed | 11 min | 98/98 | 10-cilium-netpol (6) replaces 10-static-analysis |

The first run of cks-real-2 gave 97/98: the node check added to real-2/07 changed the value of `STATUS`, and the
later mkdir check still compared it with "Running". Fixed, tested alone (pass, wrong answer fails), then the mock ran
again from a clean rebuild: 98/98.

New weights. real-2: 01 netpol-multi 5, 02 netpol-ssh 3, 04 rbac 8, 14 falco-rule-output 8, 16 audit 9. real-3:
01 netpol-https-egress 6, 02 verify-binaries 4, 09 sbom 9, 11 trivy 8. Domains (CS, CH, SH, MV, SC, MR):
real-1 16, 17, 9, 18, 19, 19; real-2 16, 15, 10, 20, 20, 17; real-3 16, 15, 10, 20, 17, 20. PSA stays in real-2 and
real-3, immutable in real-1 and real-3, static analysis in real-1 and real-2.

Findings:
- `provision/incus.sh`: `incus storage list | grep -q default` under pipefail failed the first rebuild ("Incus is not
  initialized"). grep exits early and incus gets SIGPIPE. Fixed: read the lists into variables first.
- Cilium 1.20 lists Kubernetes 1.33 to 1.36 as tested. All Cilium tasks also pass on 1.37 (after the upgrade task).
- No change to `server/`: remote hosts need only ssh from the controlplane.

## Mock 4 (cks-real-4, Sunday before the exam)

Nine new variants of the high-weight topics, with other names, paths and values than the bank and Mocks 1 to 3.
Order: pod tasks first, kube-apiserver tasks last (an apiserver restart makes the scheduler lose its lease).
Tested on 2026-12-12 with the method above (setup twice, fails before, reference solution passes, setup plus a
wrong answer gives some FAIL lines). Solutions: `dev/solutions/cks-real-4__<id>.sh`. Wrong answers:
`dev/wrong/cks-real-4__<id>.sh`.

| Task | Weight | Checks | Fails before | Passes after | Wrong answer | Notes |
|---|---|---|---|---|---|---|
| 01-psa-baseline-cleanup | 6 | 4 | 4/4 | OK | 1/4 (privileged pod `debug` left running) | Enforce baseline, warn and audit restricted. |
| 02-immutable-find-paths | 6 | 4 | 4/4 | OK | 1/4 (no emptyDir for /tmp: CrashLoop) | nginx-unprivileged writes only /tmp. The write test uses /etc/nginx (writable in the image). |
| 03-apparmor-deployment | 6 | 5 | 5/5 | OK | 4/5 (file name used as profile name) | Profile `k16s-web-guard` in file `web-guard`. `appArmorProfile` field, pod on controlplane. |
| 04-rbac-sa-projected-token | 7 | 6 | 6/6 | OK | 3/6 (two `rules:` keys, list with resourceNames, no projected token) | Uses `k16s_can`. |
| 05-cis-kube-bench-bind | 5 | 4 | 4/4 | OK | 1/4 (scheduler not fixed) | 1.3.2, 1.3.7, 1.4.2. Setup keeps `--use-service-account-credentials=true`. The lab's kubeadm config sets bind-address 0.0.0.0 and its probes have no host; setup adds `host: 127.0.0.1` to the probes (as in a default kubeadm manifest), else the pods never get Ready on 127.0.0.1. |
| 06-audit-policy-fix-order | 7 | 7 | 7/7 | OK | 6/7 (catch-all None first, no maxsize) | `pods/exec` rule without verbs, tested with a real `kubectl exec`. |
| 07-encryption-at-rest-vault | 7 | 6 | 6/6 | OK | 4/6 (identity first, secrets not rewritten) | Same reset as b02. Key name `k4key`: the etcd prefix is 23 bytes. Setup after a solved run: about 110 s. |
| 08-image-policy-webhook-fix | 7 | 6 | 6/6 | OK | 1/6 (defaultAllow true) | Same backend as b03, strict namespace `img-secure`. kubeconfig has a wrong port and a wrong CA path. NodeRestriction is not checked (task 09 asks for it). |
| 09-apiserver-anonymous-noderestriction | 6 | 7 | 4/7 | OK | 1/7 (plugin list replaced) | As b16, file `/etc/kubernetes/auth/anonymous.yaml`. |

Smoke test: all setups in order on one cluster, rc=0, then every check that counts failed. Findings fixed:
- Setups 01, 02, 03, 04 now also force-delete the ReplicaSets and pods by label. Before, a new Deployment adopted
  the ReplicaSet of a solved run and its pods kept running.
- `ps -eo args` replaced by `ps -ewwo args` in the copied checks (no width limit).
- First run in real exam mode (fresh rebuild) failed. (1) Setup 05 removed `--use-service-account-credentials`
  (1.3.3): the controller-manager then runs with its own user, which cannot create ReplicaSets, so no Deployment
  rolled out until task 05 was solved. Task 05 now uses 1.3.2 (`--profiling=false`) and setup keeps the flag.
  (2) Setup 06 ran while the controller-manager restarted (after setup 05): the new namespace had no default
  ServiceAccount, `kubectl run` failed and the setup stopped before it wrote the policy. Setup 06 now writes the
  files first and waits for (or creates) the default ServiceAccount.
- A copy of a manifest left in `/etc/kubernetes/manifests` (`kube-apiserver.yaml1`) made the kubelet run the
  wrong kube-apiserver: two static pods with one name. Keep backups outside that folder.

## CKAD Mock 1 (ckad-real-1)

Source: `ckad/plans/01-ckad-mock.md` and `ckad/real-exam-research.md` in the Kubestronaut folder. 17 tasks
from real exam reports 2025 to 2026, weights 100. Tested on 2026-12-21 after a fresh `make rebuild`
(controlplane v1.37.4, node01/node02 LXC, Calico, kube-proxy iptables). Lab extras from
`provision/profiles/ckad.sh` (run by the cks profile): podman 4.9.3 + podman-docker, uidmap, slirp4netns,
netavark, aardvark-dns, docker.io mirror for podman, Traefik chart 43.3.1 (v3.8.2, IngressClass
`traefik`, NodePort 30080).

Per task (`dev/.lab/run.sh`): setup, grade (must fail), solution, grade (must be full), setup, wrong
answer, grade (must lose the named checks). All 17 OK. Each wrong answer failed exactly the checks named in
the header of its `dev/wrong/` script.

| Task | Checks | Before | Wrong answer fails |
|---|---|---|---|
| 01-image-build-oci | 4 | 4/4 fail | plain `podman save` (docker-archive): 3 |
| 02-cronjob-manual-job | 6 | 6/6 fail | schedule `30 * * * *`, Job with `--image`: 1, 5 |
| 03-logging-sidecar | 5 | 4/5 fail | sidecar with its own emptyDir: 2, 5 |
| 04-canary | 4 | 3/4 fail | v1 left at 10: 2, 4 |
| 05-rollout-undo | 3 | 3/3 fail | revision 2 (1.26) and `"0%"`: 1, 2, 3 |
| 06-kustomize-overlay | 5 | 4/5 fail | base edited and applied: 1 to 5 |
| 07-helm-releases | 5 | 4/5 fail | reinstall + Service patch: 4, 5 |
| 08-deprecated-api | 3 | 3/3 fail | pathType ImplementationSpecific: 3 |
| 09-probes | 5 | 4/5 fail | period 10, httpGet liveness: 1, 2 |
| 10-crashloop-logs | 4 | 2/4 fail | whole log in the file, mount without subPath: 1, 2 |
| 11-secret-env | 5 | 4/5 fail | Secret from echo (newline), DB_HOST plain: 1, 3, 4 |
| 12-security-context | 5 | 4/5 fail | user only on container app: 1, 2 |
| 13-sa-rbac-logs | 6 | 5/6 fail | one rule with 2 verbs x 2 resources: 3 |
| 14-resource-quota | 4 | 3/4 fail | requests only: 2, 3 |
| 15-ingress-create | 6 | 5/6 fail | `--rule` without `*` (Exact): 2 to 5 |
| 16-ingress-service-fix | 6 | 5/6 fail | selector not fixed, random nodePort: 1, 3, 4, 5 |
| 17-netpol-labels | 4 | 3/4 fail | only the client labels: 1, 2, 3 |

End to end in real exam mode through the server API (all 17 setups in order on one cluster, baseline,
End Exam): all solutions 100/100, no work 0/100. Setups and baseline took 71 s.

Task 01 also passes as user candidate with rootless `docker build/save/run` (podman-docker).

Found and fixed during the test:
- Traefik chart 43 rejects `service.type`: it is `service.spec.type`. The chart version is pinned.
- `k16s_saved_matches` failed when the dry-run printed an API server warning before the JSON (task 08
  keeps the deprecated `kubernetes.io/ingress.class` annotation). The helper now parses from the first `{`.

## CKAD Mock 2 (ckad-real-2)

Source: `ckad/plans/02-ckad-mock-2.md` in the Kubestronaut folder. 17 tasks, weights 100, new scenarios for the
most reported task types. Tested on 2026-12-22 on the same lab as Mock 1 (v1.37.4, Traefik v3.8.2), with the
same method. All 17 OK. Each wrong answer failed exactly the checks named in its `dev/wrong/` header.

| Task | Checks | Before | Wrong answer fails |
|---|---|---|---|
| 01-image-build-tags | 4 | 3/4 fail | build arg not passed: 2, 4 |
| 02-job-parallel | 4 | 4/4 fail | completions and parallelism swapped, no TTL: 2, 3, 4 |
| 03-init-container | 5 | 4/5 fail | nginx does not mount the volume: 2, 5 |
| 04-pv-pvc | 4 | 4/4 fail | claim without storageClassName: 2, 3, 4 |
| 05-blue-green | 4 | 4/4 fail | selector replaced, blue deleted: 2, 4 |
| 06-rolling-update-percent | 4 | 4/4 fail | whole numbers, container not renamed: 1, 2 |
| 07-helm-values-rollback | 6 | 5/6 fail | `--set` in place of the values file, upgrade in place of rollback: 2, 3, 4 |
| 08-kustomize-patch-generator | 5 | 4/5 fail | ConfigMap made by hand: 3, 4 |
| 09-startup-probe | 4 | 2/4 fail | initialDelaySeconds on the liveness probe: 1, 2, 3 |
| 10-top-and-logs | 3 | 3/3 fail | logs of all containers: 3 |
| 11-deprecated-cronjob-hpa | 4 | 3/4 fail | HPA as autoscaling/v1: 1, 3 |
| 12-config-secret-volumes | 5 | 4/5 fail | defaultMode decimal 400: 2, 4 |
| 13-sa-view-automount | 6 | 5/6 fail | ClusterRoleBinding: 2, 4 |
| 14-requests-node-capacity | 4 | 4/4 fail | capacity in place of allocatable: 1, 2 |
| 15-readonly-nonroot | 5 | 4/5 fail | no emptyDir: 3, 4 |
| 16-ingress-two-hosts | 6 | 5/6 fail | pathType Exact: 2, 5 |
| 17-netpol-write | 8 | 7/8 fail | namespaceSelector and podSelector in one item: 1, 3, 4, 5 |

End to end in real exam mode: all solutions 100/100, then no work on the same (solved) cluster 0/100. All
setups and baselines took about 80 s.

Found and fixed during the test:
- Traefik v3.8.2 ignores `spec.defaultBackend` when the Ingress also has rules: it returns 404. Task 16 keeps the
  default backend but grades only the Ingress object, and the task text says so.

Findings:
- `kubectl top` works for pods on the LXC workers. node02 capacity (8113500Ki) is more than allocatable (8011100Ki).
- The exam UI no longer shows the task weight, like the real exam. Scoring still uses the weights.
