package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// RBAC objects for TestRbacCan. A fake kubectl prints them, so the test
// needs no cluster.
const rbacSample = `{"apiVersion":"v1","kind":"List","items":[
{"kind":"ClusterRole","metadata":{"name":"cluster-admin"},"rules":[{"apiGroups":["*"],"resources":["*"],"verbs":["*"]},{"nonResourceURLs":["*"],"verbs":["*"]}]},
{"kind":"ClusterRole","metadata":{"name":"secret-reader"},"rules":[{"apiGroups":[""],"resources":["secrets"],"verbs":["get","list","watch"]}]},
{"kind":"ClusterRole","metadata":{"name":"cm-all"},"rules":[{"apiGroups":[""],"resources":["configmaps"],"verbs":["*"]}]},
{"kind":"ClusterRole","metadata":{"name":"exec-any"},"rules":[{"apiGroups":[""],"resources":["*/exec"],"verbs":["create"]}]},
{"kind":"Role","metadata":{"name":"one-secret","namespace":"billing"},"rules":[{"apiGroups":[""],"resources":["secrets"],"verbs":["get"],"resourceNames":["stripe-api-key"]}]},
{"kind":"Role","metadata":{"name":"deploy","namespace":"ci"},"rules":[{"apiGroups":["apps"],"resources":["deployments"],"verbs":["get","list"]}]},
{"kind":"RoleBinding","metadata":{"name":"one-secret","namespace":"billing"},"roleRef":{"kind":"Role","name":"one-secret"},"subjects":[{"kind":"ServiceAccount","name":"report-exporter"}]},
{"kind":"RoleBinding","metadata":{"name":"deploy","namespace":"ci"},"roleRef":{"kind":"Role","name":"deploy"},"subjects":[{"kind":"Group","name":"system:serviceaccounts:ci"}]},
{"kind":"RoleBinding","metadata":{"name":"cm","namespace":"ci"},"roleRef":{"kind":"ClusterRole","name":"cm-all"},"subjects":[{"kind":"ServiceAccount","name":"deployer","namespace":"ci"}]},
{"kind":"RoleBinding","metadata":{"name":"exec","namespace":"ci"},"roleRef":{"kind":"ClusterRole","name":"exec-any"},"subjects":[{"kind":"User","name":"dev"}]},
{"kind":"ClusterRoleBinding","metadata":{"name":"secret-readers"},"roleRef":{"kind":"ClusterRole","name":"secret-reader"},"subjects":[{"kind":"User","name":"audit-bot"}]}
]}`

func TestRbacCan(t *testing.T) {
	if _, err := exec.LookPath("python3"); err != nil {
		t.Skip("python3 not found")
	}
	dir := t.TempDir()
	data := filepath.Join(dir, "rbac.json")
	if err := os.WriteFile(data, []byte(rbacSample), 0o644); err != nil {
		t.Fatal(err)
	}
	kubectl := "#!/usr/bin/env bash\ncat " + data + "\n"
	if err := os.WriteFile(filepath.Join(dir, "kubectl"), []byte(kubectl), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", dir+":"+os.Getenv("PATH"))
	t.Setenv("TMPDIR", dir)

	SA := "system:serviceaccount:billing:report-exporter"
	D := "system:serviceaccount:ci:deployer"
	cases := []struct {
		args string
		want bool
	}{
		// SA bound by a RoleBinding to a Role with resourceNames
		{SA + " get secrets billing stripe-api-key", true},
		{SA + " get secrets billing ledger-db-password", false},
		{SA + " get secrets billing", false},
		{SA + " list secrets billing", false},
		{SA + " get secrets default stripe-api-key", false},
		{SA + " get secrets '' stripe-api-key", false},
		// group binding (system:serviceaccounts:ci)
		{D + " list deployments.apps ci", true},
		{D + " delete deployments.apps ci", false},
		{D + " list deployments ci", false}, // wrong API group
		{D + " list deployments.apps default", false},
		// wildcard verbs on a ClusterRole bound by a RoleBinding
		{D + " deletecollection configmaps ci", true},
		{D + " get configmaps default", false},
		{D + " get configmaps ''", false},
		// subresource wildcard */exec, User subject
		{"dev create pods/exec ci", true},
		{"dev create pods ci", false},
		// ClusterRoleBinding to a User, cluster-wide
		{"audit-bot list secrets ''", true},
		{"audit-bot watch secrets billing", true},
		{"audit-bot delete secrets billing", false},
		// no binding at all
		{"system:serviceaccount:ci:nobody get pods ci", false},
		{"system:serviceaccount:billing:nobody '*' '*' -A", false},
	}
	var b strings.Builder
	b.WriteString("#!/usr/bin/env bash\n")
	for _, c := range cases {
		b.WriteString("if k16s_can " + c.args + "; then echo \"Y " + strings.ReplaceAll(c.args, "'", "") + "\"; else echo \"N " + strings.ReplaceAll(c.args, "'", "") + "\"; fi\n")
	}
	b.WriteString("[ -e \"$__K16S_RBAC_FILE\" ] && echo CACHE\n")
	p := writeScript(t, wrapValidate(b.String()))
	out, err := exec.CommandContext(context.Background(), "bash", p).CombinedOutput()
	if err != nil {
		t.Fatalf("run: %v\n%s", err, out)
	}
	got := string(out)
	for _, c := range cases {
		want := "N "
		if c.want {
			want = "Y "
		}
		line := want + strings.ReplaceAll(c.args, "'", "")
		if !contains(got, line+"\n") {
			t.Errorf("want %q\n%s", line, got)
		}
	}
	if !contains(got, "CACHE") {
		t.Errorf("RBAC objects must be cached during the run: %s", got)
	}
	if left, _ := filepath.Glob(filepath.Join(dir, "k16s-rbac.*")); len(left) > 0 {
		t.Errorf("cache file left behind: %v", left)
	}
}
