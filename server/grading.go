package main

import (
	"context"
	"os"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

// CKS hub: partial scoring.
//
// Check scripts follow one convention: every check is
//   if ! <cond>; then echo "FAIL: <msg>"; exit 1; fi
// and the script ends with echo "PASS: <summary>". Upstream treats the first
// FAIL as the end of grading (all or nothing). Here the script runs inside a
// wrapper that turns "exit <non-zero>" into "count one failed check and go
// on", so every check runs. The number of checks is the number of FAIL
// messages in the script. Points = weight * passed / total, like the real
// exam, where partial work earns partial points.

type CheckResult struct {
	Passed      bool     `json:"passed"`
	Checks      int      `json:"checks_passed"`
	Total       int      `json:"checks_total"`
	Failed      []string `json:"failed"`
	Output      string   `json:"output"`
	FailedSites []int    `json:"-"`
	// Unreached holds the sites after the last printed FAIL when the script
	// ended without its marker (killed by the timeout). Nothing proves them,
	// so they count as failed.
	Unreached []int `json:"-"`
}

var (
	failSiteRe = regexp.MustCompile(`echo\s+["']?FAIL`)
	setERe     = regexp.MustCompile(`(?m)^(\s*)set\s+-([a-zA-Z]+)(.*)$`)
	pipefailRe = regexp.MustCompile(`(?m)^(\s*)set -([a-zA-Z]*)o pipefail\s*$`)
	markerRe   = regexp.MustCompile(`(?m)^__K16S__ failed=(\d+)\s*$`)
	// Each FAIL message gets its site number (FAIL@3:) so a check can be
	// tracked between runs. The number is removed before display.
	failEchoRe = regexp.MustCompile(`(echo\s+["']?)FAIL:`)
	siteRe     = regexp.MustCompile(`^FAIL@(\d+):\s*`)
)

const validatePreamble = `__K16S_FAILS=0
exit() {
  if [ "${1:-0}" != "0" ]; then __K16S_FAILS=$((__K16S_FAILS+1)); return 0; fi
  builtin exit 0
}
__K16S_RBAC_FILE="${TMPDIR:-/tmp}/k16s-rbac.$$.json"
trap 'rm -f "$__K16S_RBAC_FILE"; echo "__K16S__ failed=$__K16S_FAILS"; builtin exit $(( __K16S_FAILS > 0 ? 1 : 0 ))' EXIT
` + savedMatchesHelper + rbacCanHelper

// savedMatchesHelper is a shared check for "save the applied manifest to
// FILE" tasks. Usage in a validate.sh:
//   if ! k16s_saved_matches FILE KIND NAME [NAMESPACE]; then echo "FAIL: ..."; exit 1; fi
// It reads the object KIND/NAME from FILE (multi-document files are fine),
// lets the API server fill in defaults (create --dry-run=server under a
// temporary name), and checks that the result and the live object have
// the same fields and values outside metadata and status, in both
// directions. Lists must match item by item. Fields that only the cluster
// sets (status, a scheduled nodeName, the token volume) do not count, so a
// hand-written file and a "kubectl get -o yaml" export both pass.
const savedMatchesHelper = `k16s_saved_matches() {
  local file="$1" kind="$2" name="$3" ns="${4:-}"
  [ -f "$file" ] || { echo "saved file $file not found" >&2; return 1; }
  local nsflag=(); [ -n "$ns" ] && nsflag=(-n "$ns")
  local live norm
  live=$(kubectl get "$kind" "$name" "${nsflag[@]}" -o json 2>/dev/null) || { echo "live $kind/$name not found" >&2; return 1; }
  norm=$(python3 - "$file" "$kind" "$name" "$ns" <<'K16SPY' | kubectl create --dry-run=server -o json -f - 2>&1
import sys, json, yaml
f, kind, name, ns = sys.argv[1:5]
k = kind.lower().split('.')[0]
for d in yaml.safe_load_all(open(f)):
    if not isinstance(d, dict):
        continue
    items = d.get('items') if d.get('kind', '').endswith('List') else [d]
    for o in items or []:
        dk = str(o.get('kind', '')).lower()
        if o.get('metadata', {}).get('name') == name and (dk == k or dk + 's' == k or k.startswith(dk)):
            md = o['metadata']
            keep = {kk: md[kk] for kk in ('labels', 'annotations') if kk in md}
            keep['name'] = name + '-k16scheck'
            if ns or md.get('namespace'):
                keep['namespace'] = ns or md['namespace']
            o['metadata'] = keep
            o.pop('status', None)
            print(json.dumps(o))
            sys.exit(0)
print('object ' + kind + '/' + name + ' not in file', file=sys.stderr)
sys.exit(1)
K16SPY
) || { echo "cannot read $kind/$name from $file: $norm" >&2; return 1; }
  python3 -c '
import sys, json
# The dry-run output can start with API server warnings (2>&1), for example
# for a deprecated annotation. The JSON starts at the first "{".
a = json.loads(sys.argv[1][sys.argv[1].find("{"):]); b = json.loads(sys.argv[2])
def strip_token(o):
    # ServiceAccount admission adds a projected token volume with a random
    # name (kube-api-access-xxxxx), different on each create. Drop it.
    if isinstance(o, dict):
        for k in ("volumes", "volumeMounts"):
            if isinstance(o.get(k), list):
                o[k] = [v for v in o[k] if not str(v.get("name", "")).startswith("kube-api-access-")]
        for v in o.values(): strip_token(v)
    elif isinstance(o, list):
        for v in o: strip_token(v)
strip_token(a); strip_token(b)
def sub(x, y, path):
    if isinstance(x, dict):
        if not isinstance(y, dict): return path
        for k, v in x.items():
            if k in ("metadata", "status") and path == "": continue
            if k == "metadata" and isinstance(v, dict):
                v = {kk: vv for kk, vv in v.items() if kk in ("labels",)}
                yv = {kk: vv for kk, vv in (y.get(k) or {}).items() if kk in ("labels",)}
                r = sub(v, yv, path + "." + k)
            else:
                if k not in y: return path + "." + k
                r = sub(v, y[k], path + "." + k)
            if r: return r
        return None
    if isinstance(x, list):
        if not isinstance(y, list) or len(x) != len(y): return path
        for i, (p, q) in enumerate(zip(x, y)):
            r = sub(p, q, path + "[%d]" % i)
            if r: return r
        return None
    return None if x == y else path
# Fields that only the cluster sets: the scheduler sets nodeName.
if isinstance(a.get("spec"), dict) and isinstance(b.get("spec"), dict) and "nodeName" not in a["spec"]:
    b["spec"].pop("nodeName", None)
# Both directions: a wrong value and a field missing from the file both count.
r = sub(a, b, "") or sub(b, a, "")
if r:
    print("saved file differs from the live object at " + r, file=sys.stderr); sys.exit(1)
' "$norm" "$live"
}
`

// rbacCanHelper answers "may SUBJECT do VERB on RESOURCE?" from the RBAC
// objects alone, like the RBAC authorizer does. It does not ask the API
// server (kubectl auth can-i), so the answer stays right while the API
// server runs another authorizer (for example --authorization-mode=
// AlwaysAllow, where can-i says yes to everything). Usage in a validate.sh:
//   k16s_can SUBJECT VERB RESOURCE NAMESPACE [NAME]
// SUBJECT is a user name or system:serviceaccount:<ns>:<name> (the same
// value as --as). RESOURCE is plural[.group][/subresource], for example
// secrets, deployments.apps or pods/exec. NAMESPACE "" (or -A) asks for
// cluster-wide access, so only ClusterRoleBindings count. NAME is the
// resource name (can-i: secrets/NAME). Exit 0 means allowed.
// The RBAC objects are read once per script run (one kubectl call).
const rbacCanHelper = `k16s_can() {
  if [ ! -s "$__K16S_RBAC_FILE" ]; then
    if ! kubectl get clusterroles,clusterrolebindings,roles,rolebindings -A -o json > "$__K16S_RBAC_FILE.part" 2>/dev/null; then
      rm -f "$__K16S_RBAC_FILE.part"
      echo "k16s_can: cannot read the RBAC objects" >&2
      return 2
    fi
    mv -f "$__K16S_RBAC_FILE.part" "$__K16S_RBAC_FILE"
  fi
  python3 - "$__K16S_RBAC_FILE" "$@" <<'K16SPY'
import sys, json
a = sys.argv[1:] + ["", ""]
f, user, verb, resource, ns, name = a[:6]
if ns in ("-A", "*"):
    ns = ""
resource, _, sub = resource.partition("/")
res, _, group = resource.partition(".")
combined = res + "/" + sub if sub else res
groups = {"system:authenticated"}
p = user.split(":")
if len(p) == 4 and p[:2] == ["system", "serviceaccount"]:
    groups |= {"system:serviceaccounts", "system:serviceaccounts:" + p[2]}
items = json.load(open(f)).get("items") or []
roles, croles = {}, {}
for o in items:
    md = o.get("metadata") or {}
    if o.get("kind") == "Role":
        roles[(md.get("namespace"), md.get("name"))] = o.get("rules") or []
    elif o.get("kind") == "ClusterRole":
        croles[md.get("name")] = o.get("rules") or []
def subject_ok(s, bns):
    k = s.get("kind")
    if k == "User":
        return s.get("name") == user
    if k == "Group":
        return s.get("name") in groups
    if k == "ServiceAccount":
        return user == "system:serviceaccount:%s:%s" % (s.get("namespace") or bns, s.get("name"))
    return False
def rule_ok(r):
    if not any(v in ("*", verb) for v in r.get("verbs") or []):
        return False
    if not any(g in ("*", group) for g in r.get("apiGroups") or []):
        return False
    rr = r.get("resources") or []
    if not any(x == "*" or x == combined or (sub and x == "*/" + sub) for x in rr):
        return False
    names = r.get("resourceNames") or []
    return not names or name in names
for b in items:
    kind = b.get("kind")
    md = b.get("metadata") or {}
    if kind == "RoleBinding":
        if not ns or md.get("namespace") != ns:
            continue
    elif kind != "ClusterRoleBinding":
        continue
    if not any(subject_ok(s, md.get("namespace")) for s in b.get("subjects") or []):
        continue
    ref = b.get("roleRef") or {}
    if ref.get("kind") == "Role":
        if kind != "RoleBinding":
            continue
        rules = roles.get((md.get("namespace"), ref.get("name")), [])
    else:
        rules = croles.get(ref.get("name"), [])
    if any(rule_ok(r) for r in rules):
        sys.exit(0)
sys.exit(1)
K16SPY
}
`

// wrapValidate removes "set -e" (a failing command must not end grading)
// and adds the counting preamble after the shebang.
func wrapValidate(src string) string {
	src = setERe.ReplaceAllStringFunc(src, func(line string) string {
		m := setERe.FindStringSubmatch(line)
		flags := strings.ReplaceAll(m[2], "e", "")
		if flags == "" {
			if strings.TrimSpace(m[3]) == "" {
				return m[1] + ":"
			}
			return m[1] + "set" + m[3]
		}
		return m[1] + "set -" + flags + m[3]
	})
	// pipefail makes "kubectl ... | grep -q x" fail for a correct answer
	// (grep -q exits early, kubectl gets SIGPIPE). A check must depend only
	// on its last command, so drop it.
	src = pipefailRe.ReplaceAllStringFunc(src, func(line string) string {
		m := pipefailRe.FindStringSubmatch(line)
		if m[2] == "" {
			return m[1] + ":"
		}
		return m[1] + "set -" + m[2]
	})
	n := 0
	src = failEchoRe.ReplaceAllStringFunc(src, func(m string) string {
		n++
		sub := failEchoRe.FindStringSubmatch(m)
		return sub[1] + "FAIL@" + strconv.Itoa(n) + ":"
	})
	if strings.HasPrefix(src, "#!") {
		if i := strings.Index(src, "\n"); i >= 0 {
			return src[:i+1] + validatePreamble + src[i+1:]
		}
	}
	return validatePreamble + src
}

// validateTimeout is how long one validate.sh may run. A var so tests can
// make it short.
var validateTimeout = 60 * time.Second

func runValidate(parent context.Context, script string) CheckResult {
	raw, err := os.ReadFile(script)
	if err != nil {
		return CheckResult{Total: 1, Output: "cannot read check script: " + err.Error()}
	}
	total := len(failSiteRe.FindAllIndex(raw, -1))
	if total < 1 {
		total = 1
	}

	tmp, err := os.CreateTemp("", "k16s-validate-*.sh")
	if err != nil {
		return CheckResult{Total: total, Output: err.Error()}
	}
	defer os.Remove(tmp.Name())
	tmp.WriteString(wrapValidate(string(raw)))
	tmp.Close()

	ctx, cancel := context.WithTimeout(parent, validateTimeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, "bash", tmp.Name())
	// After the kill, a child (sleep, kubectl) can still hold the output
	// pipe open. Do not wait for it longer than this.
	cmd.WaitDelay = 5 * time.Second
	cmd.Env = append(os.Environ(), "KUBECONFIG=/etc/kubernetes/admin.conf")
	outB, runErr := cmd.CombinedOutput()
	out := string(outB)

	failed := total // no marker = crash or timeout: nothing proven
	m := markerRe.FindStringSubmatch(out)
	if m != nil {
		failed, _ = strconv.Atoi(m[1])
	}
	out = markerRe.ReplaceAllString(out, "")

	var fails []string
	var kept []string
	var sites []int
	seen := map[int]bool{}
	for _, l := range strings.Split(strings.TrimRight(out, "\n"), "\n") {
		t := strings.TrimSpace(l)
		if m := siteRe.FindStringSubmatch(t); m != nil {
			id, _ := strconv.Atoi(m[1])
			if !seen[id] {
				seen[id] = true
				sites = append(sites, id)
			}
			t = "FAIL: " + siteRe.ReplaceAllString(t, "")
			l = t
		}
		if strings.HasPrefix(t, "FAIL:") {
			fails = append(fails, strings.TrimSpace(strings.TrimPrefix(t, "FAIL:")))
		}
		// The summary PASS line is printed even after failures; hide it then.
		if failed > 0 && strings.HasPrefix(t, "PASS:") {
			continue
		}
		kept = append(kept, l)
	}
	// No marker: the script was killed (timeout) before the end. Checks run
	// in site order, so a site before the last printed FAIL that printed
	// nothing passed. Every site after it was not reached: count it failed,
	// so a timeout never gives points for unchecked items.
	var unreached []int
	if m == nil {
		last := 0
		for _, s := range sites {
			if s > last {
				last = s
			}
		}
		for s := last + 1; s <= total; s++ {
			unreached = append(unreached, s)
		}
		failed = len(sites) + len(unreached)
	}
	passedChecks := total - failed
	if passedChecks < 0 {
		passedChecks = 0
	}
	all := runErr == nil && failed == 0
	if all {
		passedChecks = total
	}
	return CheckResult{
		Passed:      all,
		Checks:      passedChecks,
		Total:       total,
		Failed:      fails,
		Output:      strings.TrimSpace(strings.Join(kept, "\n")),
		FailedSites: sites,
		Unreached:   unreached,
	}
}

// applyBaseline scores only the checks that failed right after setup (the
// work the task asks for). Checks that already passed after setup ("the pod
// exists") give no points, like the real exam. Without a baseline the plain
// count stays.
func applyBaseline(r CheckResult, baseline []int) CheckResult {
	if len(baseline) == 0 {
		return r
	}
	if r.Passed {
		r.Checks, r.Total = len(baseline), len(baseline)
		return r
	}
	if len(r.FailedSites) == 0 && len(r.Unreached) == 0 { // could not track sites: keep plain count
		return r
	}
	now := map[int]bool{}
	for _, s := range r.FailedSites {
		now[s] = true
	}
	// A baseline site the run did not reach (timeout) proves nothing: no
	// point for it. An unreached guard is not counted as broken.
	for _, s := range r.Unreached {
		now[s] = true
	}
	base := map[int]bool{}
	p := 0
	for _, b := range baseline {
		base[b] = true
		if !now[b] {
			p++
		}
	}
	// Guard checks ("do not delete X") pass after setup, so they are not in
	// the baseline. If one fails now, the candidate broke something: count
	// it as a lost item, so destructive shortcuts never give full points.
	total := len(baseline)
	for _, s := range r.FailedSites {
		if !base[s] {
			total++
		}
	}
	r.Checks, r.Total = p, total
	return r
}

func sitesString(s []int) string {
	parts := make([]string, len(s))
	for i, v := range s {
		parts[i] = strconv.Itoa(v)
	}
	return strings.Join(parts, " ")
}

func parseSites(s string) []int {
	var out []int
	for _, f := range strings.Fields(s) {
		if v, err := strconv.Atoi(f); err == nil {
			out = append(out, v)
		}
	}
	return out
}

func statusFor(r CheckResult) string {
	switch {
	case r.Passed || (r.Total > 0 && r.Checks == r.Total):
		return "passed"
	case r.Checks > 0:
		return "partial"
	default:
		return "failed"
	}
}

// jobMu serialises background prepare (exam start) and grading (exam end),
// so grading never runs while a task is still being set up.
var jobMu sync.Mutex
