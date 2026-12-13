package main

import (
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

func writeTempService(t *testing.T, content string) string {
	t.Helper()
	dir := t.TempDir()
	path := filepath.Join(dir, "service.json")
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatalf("write temp service: %v", err)
	}
	return path
}

func testRoot(t *testing.T) string {
	t.Helper()
	exe, err := os.Executable()
	if err != nil {
		t.Fatalf("os.Executable: %v", err)
	}
	return filepath.Dir(exe)
}

func listenInRange(t *testing.T) (net.Listener, int) {
	t.Helper()
	for port := servicePortFrom; port <= servicePortTo; port++ {
		listener, err := net.Listen("tcp", "127.0.0.1:"+strconv.Itoa(port))
		if err == nil {
			return listener, port
		}
	}
	t.Skip("no free port in the portable range")
	return nil, 0
}

func newInfoServer(t *testing.T, version string, pid int, password string) (*httptest.Server, int) {
	t.Helper()
	listener, port := listenInRange(t)
	body, err := json.Marshal(map[string]interface{}{"version": version, "pid": pid})
	if err != nil {
		t.Fatalf("marshal info: %v", err)
	}
	server := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/api/info" {
			http.NotFound(w, r)
			return
		}
		user, pass, ok := r.BasicAuth()
		if !ok || user != "opencode" || pass != password {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write(body)
	}))
	server.Listener = listener
	server.Start()
	t.Cleanup(server.Close)
	return server, port
}

func TestReadServiceRegistrationFromURL(t *testing.T) {
	path := writeTempService(t, `{"id":"x","version":"2.5.1","url":"http://127.0.0.1:28897","pid":42,"password":"secret"}`)
	registration, ok := readServiceRegistration(path)
	if !ok {
		t.Fatal("registration not parsed")
	}
	if registration.Port != 28897 || registration.Pid != 42 || registration.Password != "secret" {
		t.Fatalf("unexpected registration: %+v", registration)
	}
}

func TestReadServicePortFromPortField(t *testing.T) {
	path := writeTempService(t, `{"port":28896}`)
	port, ok := readServicePort(path)
	if !ok || port != 28896 {
		t.Fatalf("got port=%d ok=%v, want 28896 true", port, ok)
	}
}

func TestReadServicePortRejectsInvalid(t *testing.T) {
	for name, content := range map[string]string{
		"empty":     `{}`,
		"bad-json":  `{`,
		"bad-url":   `{"url":"http://127.0.0.1"}`,
		"no-number": `{"url":"http://127.0.0.1:abc"}`,
	} {
		t.Run(name, func(t *testing.T) {
			path := writeTempService(t, content)
			if port, ok := readServicePort(path); ok {
				t.Fatalf("got port=%d, want no port", port)
			}
		})
	}
}

func TestVerifyServiceAPI(t *testing.T) {
	_, port := newInfoServer(t, "2.5.1", 123, "secret")
	if !verifyServiceAPI(port, "secret", "2.5.1", 123) {
		t.Fatal("valid service was rejected")
	}
	for name, check := range map[string]bool{
		"wrong-password": verifyServiceAPI(port, "wrong", "2.5.1", 123),
		"wrong-version":  verifyServiceAPI(port, "secret", "2.4.6", 123),
		"wrong-pid":      verifyServiceAPI(port, "secret", "2.5.1", 124),
		"empty-password": verifyServiceAPI(port, "", "2.5.1", 123),
		"empty-version":  verifyServiceAPI(port, "secret", "", 123),
	} {
		if check {
			t.Fatalf("%s: service was accepted", name)
		}
	}
}

func TestProcessImagePathAndRootCheck(t *testing.T) {
	path, err := processImagePath(uint32(os.Getpid()))
	if err != nil {
		t.Fatalf("processImagePath: %v", err)
	}
	if path == "" {
		t.Fatal("empty process image path")
	}
	root := testRoot(t)
	if !isUnderRoot(path, root) {
		t.Fatalf("%q is not under %q", path, root)
	}
	if isUnderRoot(path, t.TempDir()) {
		t.Fatal("unrelated temp dir matched the process path")
	}
}

func TestEnsureOnboardingSettingsCreatesOnce(t *testing.T) {
	dir := t.TempDir()
	if err := os.MkdirAll(filepath.Join(dir, "desktop"), 0o755); err != nil {
		t.Fatalf("mkdir desktop: %v", err)
	}
	if err := ensureOnboardingSettings(dir, ""); err != nil {
		t.Fatalf("ensure settings: %v", err)
	}
	path := filepath.Join(dir, "desktop", "opencode.settings")
	content, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read settings: %v", err)
	}
	var values map[string]interface{}
	if err := json.Unmarshal(content, &values); err != nil {
		t.Fatalf("parse settings: %v", err)
	}
	if values["firstLaunchOnboardingComplete"] != true {
		t.Fatalf("firstLaunchOnboardingComplete=%v, want true", values["firstLaunchOnboardingComplete"])
	}

	existing := []byte(`{"firstLaunchOnboardingComplete":false,"keep":true}`)
	if err := os.WriteFile(path, existing, 0o644); err != nil {
		t.Fatalf("write existing: %v", err)
	}
	if err := ensureOnboardingSettings(dir, ""); err != nil {
		t.Fatalf("ensure settings again: %v", err)
	}
	after, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read after: %v", err)
	}
	if string(after) != string(existing) {
		t.Fatalf("existing settings were overwritten: %s", after)
	}
}

func TestPrepareServicePortWritesOnlyPort(t *testing.T) {
	root := testRoot(t)
	dataRoot := t.TempDir()
	homeRoot := filepath.Join(dataRoot, "home")
	configRoot := filepath.Join(dataRoot, "config", "opencode")
	port, err := prepareServicePort(root, dataRoot, homeRoot, configRoot, "2.5.1", "")
	if err != nil {
		t.Fatalf("prepare service port: %v", err)
	}
	if port < servicePortFrom || port > servicePortTo {
		t.Fatalf("port %d outside %d-%d", port, servicePortFrom, servicePortTo)
	}
	content, err := os.ReadFile(filepath.Join(configRoot, "service.json"))
	if err != nil {
		t.Fatalf("read config: %v", err)
	}
	var values map[string]interface{}
	if err := json.Unmarshal(content, &values); err != nil {
		t.Fatalf("parse config: %v", err)
	}
	if len(values) != 1 || int(values["port"].(float64)) != port {
		t.Fatalf("config should contain only the port: %s", content)
	}
}

func TestPrepareServicePortStaleLockfileProceeds(t *testing.T) {
	root := testRoot(t)
	dataRoot := t.TempDir()
	if err := os.MkdirAll(filepath.Join(dataRoot, "desktop"), 0o755); err != nil {
		t.Fatalf("mkdir desktop: %v", err)
	}
	if err := os.WriteFile(filepath.Join(dataRoot, "desktop", "lockfile"), nil, 0o644); err != nil {
		t.Fatalf("write lockfile: %v", err)
	}
	homeRoot := filepath.Join(dataRoot, "home")
	configRoot := filepath.Join(dataRoot, "config", "opencode")
	port, err := prepareServicePort(root, dataRoot, homeRoot, configRoot, "2.5.1", "")
	if err != nil {
		t.Fatalf("prepare service port: %v", err)
	}
	if port < servicePortFrom || port > servicePortTo {
		t.Fatalf("stale lockfile blocked port selection: port=%d", port)
	}
	if _, err := os.Stat(filepath.Join(configRoot, "service.json")); err != nil {
		t.Fatalf("config service.json not written: %v", err)
	}
}

func spawnFakeDesktop(t *testing.T, root string) {
	t.Helper()
	source := filepath.Join(os.Getenv("SystemRoot"), "System32", "ping.exe")
	if _, err := os.Stat(source); err != nil {
		t.Skip("ping.exe not available")
	}
	dest := filepath.Join(root, "OpenCode-Desktop.exe")
	content, err := os.ReadFile(source)
	if err != nil {
		t.Skipf("read ping.exe: %v", err)
	}
	if err := os.WriteFile(dest, content, 0o755); err != nil {
		t.Skipf("copy ping.exe: %v", err)
	}
	command := exec.Command(dest, "-n", "30", "127.0.0.1")
	command.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	if err := command.Start(); err != nil {
		t.Skipf("start fake desktop: %v", err)
	}
	t.Cleanup(func() {
		_ = command.Process.Kill()
		_, _ = command.Process.Wait()
	})
	for i := 0; i < 50; i++ {
		if hasLivePortableInstance(root, "") {
			return
		}
		time.Sleep(100 * time.Millisecond)
	}
	t.Fatal("fake desktop process was not detected")
}

func TestPrepareServicePortLiveLockfileSkips(t *testing.T) {
	root := t.TempDir()
	spawnFakeDesktop(t, root)
	dataRoot := t.TempDir()
	if err := os.MkdirAll(filepath.Join(dataRoot, "desktop"), 0o755); err != nil {
		t.Fatalf("mkdir desktop: %v", err)
	}
	if err := os.WriteFile(filepath.Join(dataRoot, "desktop", "lockfile"), nil, 0o644); err != nil {
		t.Fatalf("write lockfile: %v", err)
	}
	homeRoot := filepath.Join(dataRoot, "home")
	configRoot := filepath.Join(dataRoot, "config", "opencode")
	port, err := prepareServicePort(root, dataRoot, homeRoot, configRoot, "2.5.1", "")
	if err != nil {
		t.Fatalf("prepare service port: %v", err)
	}
	if port != 0 {
		t.Fatalf("got port %d, want 0 with a live desktop process and lockfile", port)
	}
	if _, err := os.Stat(filepath.Join(configRoot, "service.json")); !os.IsNotExist(err) {
		t.Fatal("config service.json must not be written for a live instance")
	}
}

func TestPrepareServicePortReusesVerifiedService(t *testing.T) {
	root := testRoot(t)
	_, port := newInfoServer(t, "2.5.1", os.Getpid(), "secret")
	dataRoot := t.TempDir()
	homeRoot := filepath.Join(dataRoot, "home")
	stateDir := filepath.Join(homeRoot, ".local", "state", "opencode")
	if err := os.MkdirAll(stateDir, 0o755); err != nil {
		t.Fatalf("mkdir state: %v", err)
	}
	registration := filepath.Join(stateDir, "service.json")
	body := `{"id":"test","version":"2.5.1","url":"http://127.0.0.1:` + strconv.Itoa(port) +
		`","pid":` + strconv.Itoa(os.Getpid()) + `,"password":"secret"}`
	if err := os.WriteFile(registration, []byte(body), 0o644); err != nil {
		t.Fatalf("write registration: %v", err)
	}
	configRoot := filepath.Join(dataRoot, "config", "opencode")

	got, err := prepareServicePort(root, dataRoot, homeRoot, configRoot, "2.5.1", "")
	if err != nil {
		t.Fatalf("prepare service port: %v", err)
	}
	if got != port {
		t.Fatalf("got port %d, want reused %d", got, port)
	}
	if _, err := os.Stat(filepath.Join(configRoot, "service.json")); !os.IsNotExist(err) {
		t.Fatal("reusing a verified service must not rewrite config service.json")
	}
	if _, err := os.Stat(registration); err != nil {
		t.Fatalf("verified registration must not be quarantined: %v", err)
	}
}

func TestPrepareServicePortRejectsForeignRegistration(t *testing.T) {
	listener, port := listenInRange(t)
	defer listener.Close()

	root := t.TempDir() // does not contain the test process's executable
	dataRoot := t.TempDir()
	homeRoot := filepath.Join(dataRoot, "home")
	stateDir := filepath.Join(homeRoot, ".local", "state", "opencode")
	if err := os.MkdirAll(stateDir, 0o755); err != nil {
		t.Fatalf("mkdir state: %v", err)
	}
	registration := filepath.Join(stateDir, "service.json")
	body := `{"id":"other","version":"2.5.1","url":"http://127.0.0.1:` + strconv.Itoa(port) +
		`","pid":` + strconv.Itoa(os.Getpid()) + `,"password":"secret"}`
	if err := os.WriteFile(registration, []byte(body), 0o644); err != nil {
		t.Fatalf("write registration: %v", err)
	}
	configRoot := filepath.Join(dataRoot, "config", "opencode")

	got, err := prepareServicePort(root, dataRoot, homeRoot, configRoot, "2.5.1", "")
	if err != nil {
		t.Fatalf("prepare service port: %v", err)
	}
	if got == port {
		t.Fatalf("reused a foreign registration port %d", port)
	}
	if got < servicePortFrom || got > servicePortTo {
		t.Fatalf("new port %d outside range", got)
	}
	if _, err := os.Stat(filepath.Join(configRoot, "service.json")); err != nil {
		t.Fatalf("config service.json not written: %v", err)
	}
	if _, err := os.Stat(registration); !os.IsNotExist(err) {
		t.Fatal("foreign registration must be quarantined (renamed)")
	}
	stale, err := filepath.Glob(registration + ".stale-*")
	if err != nil || len(stale) != 1 {
		t.Fatalf("quarantined registration not found: %v %v", stale, err)
	}
}

func TestWriteServicePortOnlyDropsOtherFields(t *testing.T) {
	path := writeTempService(t, `{"port":28894,"password":"old","remote":{"route":"x"}}`)
	if err := writeServicePortOnly(path, 28898); err != nil {
		t.Fatalf("write service port: %v", err)
	}
	content, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read back: %v", err)
	}
	port, ok := readServicePort(path)
	if !ok || port != 28898 {
		t.Fatalf("got port=%d ok=%v, want 28898 true", port, ok)
	}
	for _, forbidden := range []string{"password", "remote", "old"} {
		if strings.Contains(string(content), forbidden) {
			t.Fatalf("written service.json still contains %q: %s", forbidden, content)
		}
	}
}
