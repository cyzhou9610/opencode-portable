package main

import (
	"encoding/json"
	"fmt"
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

func envToMap(t *testing.T, env []string) map[string]string {
	t.Helper()
	values := make(map[string]string, len(env))
	for _, entry := range env {
		idx := strings.IndexByte(entry, '=')
		if idx <= 0 {
			continue
		}
		key := strings.ToUpper(entry[:idx])
		if _, exists := values[key]; exists {
			t.Fatalf("duplicate environment entry for %q", key)
		}
		values[key] = entry[idx+1:]
	}
	return values
}

func TestReadServiceRegistrationFromURL(t *testing.T) {
	path := writeTempService(t, `{"id":"x","version":"2.6.7","url":"http://127.0.0.1:28897","pid":42,"password":"secret"}`)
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
	_, port := newInfoServer(t, "2.6.7", 123, "secret")
	if !verifyServiceAPI(port, "secret", "2.6.7", 123) {
		t.Fatal("valid service was rejected")
	}
	for name, check := range map[string]bool{
		"wrong-password": verifyServiceAPI(port, "wrong", "2.6.7", 123),
		"wrong-version":  verifyServiceAPI(port, "secret", "2.5.1", 123),
		"wrong-pid":      verifyServiceAPI(port, "secret", "2.6.7", 124),
		"empty-password": verifyServiceAPI(port, "", "2.6.7", 123),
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

func TestExpectedVersionReadsRootVersionFile(t *testing.T) {
	root := t.TempDir()
	if got := expectedVersion(root); got != "" {
		t.Fatalf("expected empty version without file, got %q", got)
	}
	if err := os.WriteFile(filepath.Join(root, "opencode-cli.version"), []byte("2.6.7\r\n"), 0o644); err != nil {
		t.Fatalf("write version: %v", err)
	}
	if got := expectedVersion(root); got != "2.6.7" {
		t.Fatalf("expectedVersion=%q, want 2.6.7", got)
	}
	// The legacy 2.5.1 Electron layout kept the file under resources\; it must
	// be ignored now.
	resources := filepath.Join(root, "resources")
	if err := os.MkdirAll(resources, 0o755); err != nil {
		t.Fatalf("mkdir resources: %v", err)
	}
	if err := os.WriteFile(filepath.Join(resources, "opencode-cli.version"), []byte("2.5.1"), 0o644); err != nil {
		t.Fatalf("write legacy version: %v", err)
	}
	if got := expectedVersion(root); got != "2.6.7" {
		t.Fatalf("legacy resources version leaked: %q", got)
	}
}

func TestServicePathsUse26Layout(t *testing.T) {
	dataRoot := filepath.Join("root", "data")
	if got, want := serviceRegistrationPath(dataRoot), filepath.Join(dataRoot, "state", "opencode", "service.json"); got != want {
		t.Fatalf("serviceRegistrationPath=%q, want %q", got, want)
	}
	if got, want := serviceConfigPath(dataRoot), filepath.Join(dataRoot, "config", "opencode", "service.json"); got != want {
		t.Fatalf("serviceConfigPath=%q, want %q", got, want)
	}
}

func TestChildEnvironmentScrubsInheritedOpenCodeVars(t *testing.T) {
	t.Setenv("OPENCODE_SERVER_URL", "http://127.0.0.1:4096")
	t.Setenv("opencode_config_dir", `C:\bogus\config`)
	t.Setenv("OpenCode_Disable_Autoupdate", "0")
	t.Setenv("RUNE_DIRS_ROOT", `C:\bogus\rune`)
	t.Setenv("rune_extra", "bogus")
	t.Setenv("XDG_DATA_HOME", `C:\bogus\data`)
	t.Setenv("XDG_CONFIG_HOME", `C:\bogus\xdg-config`)
	t.Setenv("USERPROFILE", `C:\Users\someone-real`)
	t.Setenv("TEMP", `C:\Users\someone-real\Temp`)
	t.Setenv("KEEP_THIS_VARIABLE", "yes")

	overrides := map[string]string{
		"OPENCODE_CONFIG_DIR":         `D:\portable\data\config\opencode`,
		"OPENCODE_DISABLE_AUTOUPDATE": "1",
		"RUNE_DIRS_ROOT":              `D:\portable\data\rune`,
		"XDG_DATA_HOME":               `D:\portable\data\data`,
		"USERPROFILE":                 `D:\portable\data\home`,
		"TEMP":                        `D:\portable\data\tmp`,
		"TMP":                         `D:\portable\data\tmp`,
		"TMPDIR":                      `D:\portable\data\tmp`,
	}
	env := childEnvironment(overrides)
	values := envToMap(t, env)

	for _, name := range []string{"OPENCODE_SERVER_URL", "RUNE_EXTRA", "XDG_CONFIG_HOME"} {
		if value, ok := values[name]; ok {
			t.Fatalf("%s leaked into child environment: %q", name, value)
		}
	}
	for name, want := range overrides {
		if got := values[strings.ToUpper(name)]; got != want {
			t.Fatalf("%s=%q, want override %q", name, got, want)
		}
	}
	if got := values["KEEP_THIS_VARIABLE"]; got != "yes" {
		t.Fatalf("unrelated environment variable lost: %q", got)
	}
}

func TestPrepareServicePortWritesOnlyPort(t *testing.T) {
	root := testRoot(t)
	dataRoot := t.TempDir()
	port, err := prepareServicePort(root, dataRoot, "2.6.7", "")
	if err != nil {
		t.Fatalf("prepare service port: %v", err)
	}
	if port < servicePortFrom || port > servicePortTo {
		t.Fatalf("port %d outside %d-%d", port, servicePortFrom, servicePortTo)
	}
	configPath := serviceConfigPath(dataRoot)
	content, err := os.ReadFile(configPath)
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

func spawnFakeProcess(t *testing.T, dest string) {
	t.Helper()
	source := filepath.Join(os.Getenv("SystemRoot"), "System32", "ping.exe")
	if _, err := os.Stat(source); err != nil {
		t.Skip("ping.exe not available")
	}
	content, err := os.ReadFile(source)
	if err != nil {
		t.Skipf("read ping.exe: %v", err)
	}
	if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
		t.Skipf("mkdir for fake process: %v", err)
	}
	if err := os.WriteFile(dest, content, 0o755); err != nil {
		t.Skipf("copy ping.exe: %v", err)
	}
	command := exec.Command(dest, "-n", "30", "127.0.0.1")
	command.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	if err := command.Start(); err != nil {
		t.Skipf("start fake process: %v", err)
	}
	t.Cleanup(func() {
		_ = command.Process.Kill()
		_, _ = command.Process.Wait()
	})
}

func waitForLiveInstance(t *testing.T, root string) {
	t.Helper()
	for i := 0; i < 50; i++ {
		if hasLivePortableInstance(root, "") {
			return
		}
		time.Sleep(100 * time.Millisecond)
	}
	t.Fatalf("fake process under %q was not detected", root)
}

func TestHasLivePortableInstanceDetectsDesktopAndCliUnderRoot(t *testing.T) {
	desktopRoot := t.TempDir()
	spawnFakeProcess(t, filepath.Join(desktopRoot, "OpenCode-Desktop.exe"))
	waitForLiveInstance(t, desktopRoot)

	cliRoot := t.TempDir()
	spawnFakeProcess(t, filepath.Join(cliRoot, "data", "rune", "data", "rune-opencode", "cli", "2.6.7-x64-test", "opencode-cli.exe"))
	waitForLiveInstance(t, cliRoot)
	if hasLivePortableInstance(t.TempDir(), "") {
		t.Fatal("processes under another root must not match")
	}
}

func TestPrepareServicePortLiveInstanceSkips(t *testing.T) {
	root := t.TempDir()
	spawnFakeProcess(t, filepath.Join(root, "OpenCode-Desktop.exe"))
	waitForLiveInstance(t, root)

	dataRoot := t.TempDir()
	registration := serviceRegistrationPath(dataRoot)
	if err := os.MkdirAll(filepath.Dir(registration), 0o755); err != nil {
		t.Fatalf("mkdir state: %v", err)
	}
	body := `{"id":"stale","version":"2.6.7","url":"http://127.0.0.1:28900","pid":` + strconv.Itoa(os.Getpid()) + `,"password":"secret"}`
	if err := os.WriteFile(registration, []byte(body), 0o644); err != nil {
		t.Fatalf("write registration: %v", err)
	}

	port, err := prepareServicePort(root, dataRoot, "2.6.7", "")
	if err != nil {
		t.Fatalf("prepare service port: %v", err)
	}
	if port != 0 {
		t.Fatalf("got port %d, want 0 with a live desktop process", port)
	}
	if _, err := os.Stat(serviceConfigPath(dataRoot)); !os.IsNotExist(err) {
		t.Fatal("config service.json must not be written for a live instance")
	}
	if _, err := os.Stat(registration); err != nil {
		t.Fatalf("registration must not be quarantined while an instance is alive: %v", err)
	}
	stale, err := filepath.Glob(registration + ".stale-*")
	if err != nil {
		t.Fatalf("glob stale: %v", err)
	}
	if len(stale) != 0 {
		t.Fatalf("unexpected quarantined registration: %v", stale)
	}
}

func TestPrepareServicePortReusesVerifiedService(t *testing.T) {
	root := testRoot(t)
	_, port := newInfoServer(t, "2.6.7", os.Getpid(), "secret")
	dataRoot := t.TempDir()
	registration := serviceRegistrationPath(dataRoot)
	if err := os.MkdirAll(filepath.Dir(registration), 0o755); err != nil {
		t.Fatalf("mkdir state: %v", err)
	}
	body := `{"id":"test","version":"2.6.7","url":"http://127.0.0.1:` + strconv.Itoa(port) +
		`","pid":` + strconv.Itoa(os.Getpid()) + `,"password":"secret"}`
	if err := os.WriteFile(registration, []byte(body), 0o644); err != nil {
		t.Fatalf("write registration: %v", err)
	}

	got, err := prepareServicePort(root, dataRoot, "2.6.7", "")
	if err != nil {
		t.Fatalf("prepare service port: %v", err)
	}
	if got != port {
		t.Fatalf("got port %d, want reused %d", got, port)
	}
	if _, err := os.Stat(serviceConfigPath(dataRoot)); !os.IsNotExist(err) {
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
	registration := serviceRegistrationPath(dataRoot)
	if err := os.MkdirAll(filepath.Dir(registration), 0o755); err != nil {
		t.Fatalf("mkdir state: %v", err)
	}
	body := `{"id":"other","version":"2.6.7","url":"http://127.0.0.1:` + strconv.Itoa(port) +
		`","pid":` + strconv.Itoa(os.Getpid()) + `,"password":"secret"}`
	if err := os.WriteFile(registration, []byte(body), 0o644); err != nil {
		t.Fatalf("write registration: %v", err)
	}

	got, err := prepareServicePort(root, dataRoot, "2.6.7", "")
	if err != nil {
		t.Fatalf("prepare service port: %v", err)
	}
	if got == port {
		t.Fatalf("reused a foreign registration port %d", port)
	}
	if got < servicePortFrom || got > servicePortTo {
		t.Fatalf("new port %d outside range", got)
	}
	if _, err := os.Stat(serviceConfigPath(dataRoot)); err != nil {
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

func TestQuarantineServiceRegistrationUsesUniqueNames(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "service.json")
	for _, content := range []string{"first-registration", "second-registration"} {
		if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
			t.Fatalf("write registration: %v", err)
		}
		if err := quarantineServiceRegistration(path, ""); err != nil {
			t.Fatalf("quarantine: %v", err)
		}
		if _, err := os.Stat(path); !os.IsNotExist(err) {
			t.Fatalf("registration still present after quarantine: %v", err)
		}
	}
	stale, err := filepath.Glob(path + ".stale-*")
	if err != nil {
		t.Fatalf("glob stale: %v", err)
	}
	if len(stale) != 2 {
		t.Fatalf("got %d quarantined files, want 2: %v", len(stale), stale)
	}
	seen := map[string]bool{}
	for _, file := range stale {
		content, err := os.ReadFile(file)
		if err != nil {
			t.Fatalf("read quarantined file: %v", err)
		}
		seen[string(content)] = true
	}
	for _, want := range []string{"first-registration", "second-registration"} {
		if !seen[want] {
			t.Fatalf("quarantined content %q was lost: %v", want, stale)
		}
	}
}

func TestPrepareServicePortQuarantineFailureReturnsError(t *testing.T) {
	root := t.TempDir() // does not contain the test process's executable
	dataRoot := t.TempDir()
	registration := serviceRegistrationPath(dataRoot)
	if err := os.MkdirAll(filepath.Dir(registration), 0o755); err != nil {
		t.Fatalf("mkdir state: %v", err)
	}
	// Port 28894 is outside the portable range, so the registration is untrusted.
	body := `{"id":"stale","version":"2.6.7","url":"http://127.0.0.1:28894","pid":` +
		strconv.Itoa(os.Getpid()) + `,"password":"secret"}`
	if err := os.WriteFile(registration, []byte(body), 0o644); err != nil {
		t.Fatalf("write registration: %v", err)
	}

	originalRename := renamePath
	renamePath = func(oldpath, newpath string) error {
		return os.ErrPermission
	}
	t.Cleanup(func() { renamePath = originalRename })

	port, err := prepareServicePort(root, dataRoot, "2.6.7", "")
	if err == nil {
		t.Fatalf("prepareServicePort succeeded with port %d, want quarantine error", port)
	}
	if !strings.Contains(err.Error(), "quarantine") {
		t.Fatalf("unexpected error: %v", err)
	}
	if _, statErr := os.Stat(registration); statErr != nil {
		t.Fatalf("untrusted registration disappeared despite failed quarantine: %v", statErr)
	}
	if _, statErr := os.Stat(serviceConfigPath(dataRoot)); !os.IsNotExist(statErr) {
		t.Fatalf("config service.json must not be written when quarantine fails: %v", statErr)
	}
}

func freePortInRange(t *testing.T) int {
	t.Helper()
	for port := servicePortFrom; port <= servicePortTo; port++ {
		listener, err := net.Listen("tcp", "127.0.0.1:"+strconv.Itoa(port))
		if err == nil {
			_ = listener.Close()
			return port
		}
	}
	t.Skip("no free port in the portable range")
	return 0
}

func assertPreservedServiceConfig(t *testing.T, path string, wantPort int) {
	t.Helper()
	content, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read config: %v", err)
	}
	if !strings.HasSuffix(string(content), "\n") {
		t.Fatalf("config is not newline-terminated: %q", content)
	}
	var obj map[string]interface{}
	if err := json.Unmarshal(content, &obj); err != nil {
		t.Fatalf("parse config: %v: %s", err, content)
	}
	if got := int(obj["port"].(float64)); got != wantPort {
		t.Fatalf("port=%d, want %d: %s", got, wantPort, content)
	}
	if got := obj["password"]; got != "keep-secret" {
		t.Fatalf("password=%v, want keep-secret: %s", got, content)
	}
	if got := obj["remoteAccepted"]; got != true {
		t.Fatalf("remoteAccepted=%v, want true: %s", got, content)
	}
	if got := obj["hostname"]; got != "keep-host" {
		t.Fatalf("hostname=%v, want keep-host: %s", got, content)
	}
	if got := obj["disabled"]; got != false {
		t.Fatalf("disabled=%v, want false: %s", got, content)
	}
	remote, ok := obj["remote"].(map[string]interface{})
	if !ok || remote["route"] != "keep-route" {
		t.Fatalf("remote.route not preserved: %s", content)
	}
	env, ok := obj["env"].(map[string]interface{})
	if !ok || env["PAIR_TEST"] != "1" {
		t.Fatalf("env not preserved: %s", content)
	}
	cors, ok := obj["cors"].([]interface{})
	if !ok || len(cors) != 1 || cors[0] != "http://example.test" {
		t.Fatalf("cors not preserved: %s", content)
	}
}

const richServiceConfigFormat = `{
  "port": %d,
  "password": "keep-secret",
  "remote": {"route": "keep-route", "enabled": true},
  "remoteAccepted": true,
  "hostname": "keep-host",
  "cors": ["http://example.test"],
  "env": {"PAIR_TEST": "1"},
  "disabled": false,
  "unknown": {"nested": 1}
}
`

func writeRichServiceConfig(t *testing.T, path string, port int) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatalf("mkdir service config dir: %v", err)
	}
	if err := os.WriteFile(path, []byte(fmt.Sprintf(richServiceConfigFormat, port)), 0o644); err != nil {
		t.Fatalf("write rich service config: %v", err)
	}
}

func TestWriteServiceConfigPortPreservesAllOtherFields(t *testing.T) {
	path := writeTempService(t, fmt.Sprintf(richServiceConfigFormat, 28894))
	preserved, err := writeServiceConfigPort(path, 28898)
	if err != nil {
		t.Fatalf("write service config port: %v", err)
	}
	wantFields := "cors,disabled,env,hostname,password,remote,remoteAccepted,unknown"
	if got := strings.Join(preserved, ","); got != wantFields {
		t.Fatalf("preserved fields=%q, want %q", got, wantFields)
	}
	port, ok := readServicePort(path)
	if !ok || port != 28898 {
		t.Fatalf("got port=%d ok=%v, want 28898 true", port, ok)
	}
	assertPreservedServiceConfig(t, path, 28898)
	content, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read back: %v", err)
	}
	var obj map[string]interface{}
	if err := json.Unmarshal(content, &obj); err != nil {
		t.Fatalf("parse back: %v", err)
	}
	unknown, ok := obj["unknown"].(map[string]interface{})
	if !ok || int(unknown["nested"].(float64)) != 1 {
		t.Fatalf("unknown field not preserved: %s", content)
	}
}

func TestWriteServiceConfigPortWritesPortOnlyForMissingOrInvalidConfig(t *testing.T) {
	cases := []struct {
		name    string
		exists  bool
		content string
	}{
		{name: "missing", exists: false},
		{name: "empty", exists: true, content: ""},
		{name: "bad-json", exists: true, content: "{"},
		{name: "array", exists: true, content: `[{"port":1}]`},
		{name: "null", exists: true, content: `null`},
		{name: "scalar", exists: true, content: `"not-an-object"`},
		{name: "trailing", exists: true, content: `{"port":1} extra`},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			dir := t.TempDir()
			path := filepath.Join(dir, "service.json")
			if tc.exists {
				if err := os.WriteFile(path, []byte(tc.content), 0o644); err != nil {
					t.Fatalf("write config: %v", err)
				}
			}
			preserved, err := writeServiceConfigPort(path, 28899)
			if err != nil {
				t.Fatalf("write service config port: %v", err)
			}
			if len(preserved) != 0 {
				t.Fatalf("preserved=%v, want none", preserved)
			}
			content, err := os.ReadFile(path)
			if err != nil {
				t.Fatalf("read config: %v", err)
			}
			var obj map[string]interface{}
			if err := json.Unmarshal(content, &obj); err != nil {
				t.Fatalf("parse config: %v", err)
			}
			if len(obj) != 1 || int(obj["port"].(float64)) != 28899 {
				t.Fatalf("config should contain only port 28899: %s", content)
			}
			if tmp, _ := filepath.Glob(filepath.Join(dir, "service.json.tmp-*")); len(tmp) != 0 {
				t.Fatalf("leftover temp files: %v", tmp)
			}
		})
	}
}

func TestPrepareServicePortPreservesConfigAndPrefersExistingPort(t *testing.T) {
	root := testRoot(t)
	dataRoot := t.TempDir()
	port := freePortInRange(t)
	configPath := serviceConfigPath(dataRoot)
	writeRichServiceConfig(t, configPath, port)

	got, err := prepareServicePort(root, dataRoot, "2.6.7", "")
	if err != nil {
		t.Fatalf("prepare service port: %v", err)
	}
	if got != port {
		t.Fatalf("got port %d, want preferred existing free port %d", got, port)
	}
	assertPreservedServiceConfig(t, configPath, port)
}

func TestPrepareServicePortPreservesConfigWhenExistingPortBusy(t *testing.T) {
	root := testRoot(t)
	dataRoot := t.TempDir()
	var listener net.Listener
	busyPort := 0
	for port := servicePortFrom; port <= servicePortTo; port++ {
		ln, err := net.Listen("tcp", "127.0.0.1:"+strconv.Itoa(port))
		if err == nil {
			listener = ln
			busyPort = port
			break
		}
	}
	if listener == nil {
		t.Skip("no free port in the portable range")
	}
	defer listener.Close()
	configPath := serviceConfigPath(dataRoot)
	writeRichServiceConfig(t, configPath, busyPort)

	got, err := prepareServicePort(root, dataRoot, "2.6.7", "")
	if err != nil {
		t.Fatalf("prepare service port: %v", err)
	}
	if got == busyPort {
		t.Fatalf("selected busy existing port %d", got)
	}
	if got < servicePortFrom || got > servicePortTo {
		t.Fatalf("new port %d outside %d-%d", got, servicePortFrom, servicePortTo)
	}
	assertPreservedServiceConfig(t, configPath, got)
}
