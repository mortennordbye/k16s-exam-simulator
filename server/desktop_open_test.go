package main

import "testing"

func TestAllowedDocURL(t *testing.T) {
	ok := []string{"https://kubernetes.io/docs/", "https://falco.org/docs/", "https://docs.cilium.io/", "https://helm.sh/docs/"}
	bad := []string{"http://kubernetes.io/docs/", "https://evil.example/", "https://kubernetes.io.evil.example/",
		"file:///etc/passwd", "https://user@kubernetes.io/", "https://kubernetes.io:8443/", "-new-instance", ""}
	for _, u := range ok {
		if !allowedDocURL(u) {
			t.Errorf("want allowed: %q", u)
		}
	}
	for _, u := range bad {
		if allowedDocURL(u) {
			t.Errorf("want refused: %q", u)
		}
	}
}
