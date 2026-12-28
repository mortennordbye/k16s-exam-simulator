package main

import (
	"encoding/json"
	"net/http"
	"net/url"
	"os"
	"os/exec"
)

// CKS hub: open a Quick Reference link in Firefox inside the remote desktop,
// as in the real exam, where the docs open in the exam browser.
// Only https links to the allowed doc sites are opened.
var desktopDocHosts = map[string]bool{
	"kubernetes.io":             true,
	"helm.sh":                   true,
	"falco.org":                 true,
	"etcd.io":                   true,
	"docs.cilium.io":            true,
	"istio.io":                  true,
	"kubernetes-sigs.github.io": true,
	"kubernetes.github.io":      true,
}

// allowedDocURL reports whether raw is an https link to an allowed doc site.
func allowedDocURL(raw string) bool {
	u, err := url.Parse(raw)
	if err != nil || u.Scheme != "https" || u.User != nil || u.Port() != "" {
		return false
	}
	return desktopDocHosts[u.Hostname()]
}

// desktopInstalled reports whether provision/desktop.sh ran on this machine.
// Lightweight mode never installs the desktop, laptop mode only with --desktop.
func desktopInstalled() bool {
	_, err := os.Stat("/usr/local/bin/k16s-desktop-start")
	return err == nil
}

func desktopBrowser() string {
	for _, p := range []string{"/snap/bin/firefox", "/usr/bin/firefox-esr", "/usr/bin/firefox"} {
		if _, err := os.Stat(p); err == nil {
			return p
		}
	}
	return ""
}

func handleDesktopOpen() http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			URL string `json:"url"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil || !allowedDocURL(body.URL) {
			http.Error(w, "url not allowed", http.StatusBadRequest)
			return
		}
		bin := desktopBrowser()
		if bin == "" {
			http.Error(w, "no browser in the desktop", http.StatusServiceUnavailable)
			return
		}
		// Run as the desktop user on display :1 (see provision/desktop.sh). Firefox
		// hands --new-tab to a running Firefox over the D-Bus session bus, so every
		// start (here and from the desktop) must use the same bus.
		run := "/run/user/" + candidateUID()
		cmd := exec.Command("runuser", "-u", "candidate", "--",
			"env", "DISPLAY=:1", "HOME=/home/candidate", "XDG_RUNTIME_DIR="+run,
			"DBUS_SESSION_BUS_ADDRESS=unix:path="+run+"/bus",
			bin, "--new-tab", body.URL)
		if err := cmd.Start(); err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		go cmd.Wait()
		writeJSON(w, map[string]any{"ok": true})
	}
}

func candidateUID() string {
	out, err := exec.Command("id", "-u", "candidate").Output()
	if err != nil || len(out) < 2 {
		return "1001"
	}
	return string(out[:len(out)-1])
}
