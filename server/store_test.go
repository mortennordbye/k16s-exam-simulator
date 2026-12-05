package main

import (
	"path/filepath"
	"testing"
)

// The first Check Answer press is kept even when later presses pass or the
// task is set up again.
func TestFirstPress(t *testing.T) {
	db := mustOpenDB(filepath.Join(t.TempDir(), "t.db"))
	if err := createSession(db, "s1", "cks-real-2", 7200, false); err != nil {
		t.Fatal(err)
	}
	logCheck(db, "s1", "04-rbac", "partial", 4, 9)
	upsertProgressScore(db, "s1", "04-rbac", "partial", "", 4, 9)
	logCheck(db, "s1", "04-rbac", "passed", 9, 9)
	upsertProgressScore(db, "s1", "04-rbac", "passed", "", 9, 9)
	upsertProgress(db, "s1", "10-psa", "attempted", "") // setup only, no press

	p, err := getProgress(db, "s1")
	if err != nil {
		t.Fatal(err)
	}
	r := p["04-rbac"]
	if r.Presses != 2 || r.FirstStatus != "partial" || r.FirstPassed != 4 || r.FirstTotal != 9 {
		t.Fatalf("04-rbac: got %+v", r)
	}
	if r.Status != "passed" || r.ChecksPassed != 9 {
		t.Fatalf("04-rbac last result changed: %+v", r)
	}
	if q := p["10-psa"]; q.Presses != 0 || q.FirstStatus != "" {
		t.Fatalf("10-psa: got %+v", q)
	}
	if err := logCheck(db, "s2", "x", "passed", 1, 1); err != nil {
		t.Fatal(err)
	}
	if p2, _ := getProgress(db, "s2"); p2["x"].Presses != 1 {
		t.Fatalf("press without progress row: %+v", p2["x"])
	}
}
