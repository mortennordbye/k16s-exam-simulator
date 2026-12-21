package main

import (
	"context"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func writeScript(t *testing.T, body string) string {
	t.Helper()
	p := filepath.Join(t.TempDir(), "validate.sh")
	if err := os.WriteFile(p, []byte(body), 0o755); err != nil {
		t.Fatal(err)
	}
	return p
}

func TestRunValidatePartial(t *testing.T) {
	p := writeScript(t, `#!/usr/bin/env bash
set -eo pipefail
if ! true; then
  echo "FAIL: one"
  exit 1
fi
if ! false; then
  echo "FAIL: two"
  exit 1
fi
check() { if ! [ -n "x" ]; then echo "FAIL: three"; exit 1; fi; }
check
false
echo "PASS: all good"
`)
	r := runValidate(context.Background(), p)
	if r.Total != 3 || r.Checks != 2 || r.Passed {
		t.Fatalf("want 2/3 not passed, got %d/%d passed=%v out=%q", r.Checks, r.Total, r.Passed, r.Output)
	}
	if len(r.Failed) != 1 || r.Failed[0] != "two" {
		t.Fatalf("want failed [two], got %v", r.Failed)
	}
	if contains(r.Output, "PASS: all good") {
		t.Fatalf("summary PASS line must be hidden after a failure: %q", r.Output)
	}
}

func TestRunValidateAllPass(t *testing.T) {
	p := writeScript(t, "#!/usr/bin/env bash\nset -e\nif ! true; then\n  echo \"FAIL: x\"\n  exit 1\nfi\necho \"PASS: ok\"\n")
	r := runValidate(context.Background(), p)
	if !r.Passed || r.Checks != 1 || r.Total != 1 {
		t.Fatalf("want pass 1/1, got %+v", r)
	}
}

func contains(s, sub string) bool { return len(s) >= len(sub) && (s == sub || len(sub) == 0 || indexOf(s, sub) >= 0) }
func indexOf(s, sub string) int {
	for i := 0; i+len(sub) <= len(s); i++ {
		if s[i:i+len(sub)] == sub {
			return i
		}
	}
	return -1
}

func TestApplyBaseline(t *testing.T) {
	// sites 1,2,3 exist; after setup 2 and 3 failed (1 was free).
	r := CheckResult{Checks: 2, Total: 3, FailedSites: []int{3}}
	got := applyBaseline(r, []int{2, 3})
	if got.Checks != 1 || got.Total != 2 {
		t.Fatalf("want 1/2, got %d/%d", got.Checks, got.Total)
	}
	if statusFor(applyBaseline(CheckResult{Passed: true, Checks: 3, Total: 3}, []int{3})) != "passed" {
		t.Fatal("all checks passing should be passed")
	}
}

func TestSiteNumbers(t *testing.T) {
	p := writeScript(t, "#!/usr/bin/env bash\nif ! false; then\n  echo \"FAIL: a\"\n  exit 1\nfi\nif ! false; then\n  echo \"FAIL: b\"\n  exit 1\nfi\n")
	r := runValidate(context.Background(), p)
	if len(r.FailedSites) != 2 || r.FailedSites[0] != 1 || r.FailedSites[1] != 2 {
		t.Fatalf("sites: %v", r.FailedSites)
	}
	if contains(r.Output, "FAIL@") {
		t.Fatalf("site numbers must not show: %q", r.Output)
	}
}

func TestBrokenGuardCounts(t *testing.T) {
	// baseline: work checks 2,3. Now 2,3 pass but guard 1 fails.
	got := applyBaseline(CheckResult{Checks: 2, Total: 3, FailedSites: []int{1}}, []int{2, 3})
	if got.Checks != 2 || got.Total != 3 || statusFor(got) == "passed" {
		t.Fatalf("broken guard must cost points: got %d/%d %s", got.Checks, got.Total, statusFor(got))
	}
}

func TestNoPipefail(t *testing.T) {
	for _, in := range []string{"set -eo pipefail", "set -euo pipefail", "set -o pipefail"} {
		out := wrapValidate("#!/usr/bin/env bash\n" + in + "\n")
		if contains(out, "pipefail") || contains(out, "set -e") {
			t.Fatalf("%q -> %q", in, out)
		}
	}
	// a grep -q pipeline must count as success even if the writer gets SIGPIPE
	p := writeScript(t, "#!/usr/bin/env bash\nset -eo pipefail\nif ! yes | head -c 100000 | grep -q y; then\n  echo \"FAIL: pipe\"\n  exit 1\nfi\necho \"PASS: ok\"\n")
	if r := runValidate(context.Background(), p); !r.Passed {
		t.Fatalf("pipeline check must pass: %+v", r)
	}
}

func TestTimeoutUnreachedSitesFail(t *testing.T) {
	old := validateTimeout
	validateTimeout = time.Second
	defer func() { validateTimeout = old }()
	// site 1 passes, site 2 fails, then the script hangs: sites 3 and 4
	// are never checked.
	p := writeScript(t, `#!/usr/bin/env bash
if ! true; then echo "FAIL: one"; exit 1; fi
if ! false; then echo "FAIL: two"; exit 1; fi
sleep 30
if ! true; then echo "FAIL: three"; exit 1; fi
if ! true; then echo "FAIL: four"; exit 1; fi
echo "PASS: done"
`)
	start := time.Now()
	r := runValidate(context.Background(), p)
	if time.Since(start) > 15*time.Second {
		t.Fatalf("killed validate must return soon, took %s", time.Since(start))
	}
	if r.Passed || r.Checks != 1 || r.Total != 4 {
		t.Fatalf("want 1/4 not passed, got %d/%d passed=%v out=%q", r.Checks, r.Total, r.Passed, r.Output)
	}
	if len(r.FailedSites) != 1 || r.FailedSites[0] != 2 {
		t.Fatalf("printed sites: %v", r.FailedSites)
	}
	if len(r.Unreached) != 2 || r.Unreached[0] != 3 || r.Unreached[1] != 4 {
		t.Fatalf("unreached sites: %v", r.Unreached)
	}
	// baseline 2,3,4 are work items: none of them is proven, so 0/3.
	got := applyBaseline(r, []int{2, 3, 4})
	if got.Checks != 0 || got.Total != 3 || statusFor(got) != "failed" {
		t.Fatalf("unreached baseline sites must not score: got %d/%d %s", got.Checks, got.Total, statusFor(got))
	}
	// baseline 1,3: site 1 passed before the kill, 3 was not reached.
	got = applyBaseline(r, []int{1, 3})
	if got.Checks != 1 || got.Total != 3 {
		t.Fatalf("want 1/3 (site 2 is a broken guard), got %d/%d", got.Checks, got.Total)
	}
	// killed before any FAIL: no site proven.
	p = writeScript(t, "#!/usr/bin/env bash\nsleep 30\nif ! true; then echo \"FAIL: a\"; exit 1; fi\necho \"PASS: ok\"\n")
	r = runValidate(context.Background(), p)
	if got := applyBaseline(r, []int{1}); got.Checks != 0 || got.Total != 1 {
		t.Fatalf("killed before first check: want 0/1, got %d/%d", got.Checks, got.Total)
	}
}
