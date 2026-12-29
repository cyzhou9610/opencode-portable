// OpenCode Desktop 2.6 portable launcher.
//
// Locates the portable root from its own executable path, prepares the portable
// data tree, picks a service port that cannot collide with an installed
// OpenCode (which defaults to 28894), and starts OpenCode-Desktop.exe with the
// original command line arguments.
//
// OpenCode Desktop 2.6 is a native Rust application (the thin loader
// OpenCode-Desktop.exe loads OpenCode-Desktop.dll) with a bundled Bun CLI
// sidecar. The environment set only for the child process redirects every
// writable location into <root>\data:
//   - RUNE_DIRS_ROOT=<root>\data\rune (desktop app directories)
//   - XDG_DATA_HOME/XDG_CONFIG_HOME/XDG_CACHE_HOME/XDG_STATE_HOME=<root>\data\*
//   - OPENCODE_CONFIG_DIR=<root>\data\config\opencode
//   - USERPROFILE/HOME/APPDATA/LOCALAPPDATA=<root>\data\home...
//   - TEMP/TMP/TMPDIR=<root>\data\tmp
//   - OPENCODE_DISABLE_AUTOUPDATE=1
//
// Inherited OPENCODE*, RUNE* and XDG_* variables are scrubbed first so a
// launcher started from another OpenCode session cannot leak its server or
// directories into this copy.
//
// The launcher is a Windows GUI binary (built with -H windowsgui), so it never
// opens a console window. Failures are written to data\logs\launcher.log and
// reported with a MessageBoxW dialog.
package main

import (
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

const (
	desktopExeName  = "OpenCode-Desktop.exe"
	desktopDLLName  = "OpenCode-Desktop.dll"
	title           = "OpenCode Portable"
	servicePortFrom = 28895
	servicePortTo   = 28995

	processQueryLimitedInformation = 0x1000
)

var (
	user32                         = syscall.NewLazyDLL("user32.dll")
	procMessageBoxW                = user32.NewProc("MessageBoxW")
	kernel32                       = syscall.NewLazyDLL("kernel32.dll")
	procQueryFullProcessImageNameW = kernel32.NewProc("QueryFullProcessImageNameW")
	psapi                          = syscall.NewLazyDLL("psapi.dll")
	procEnumProcesses              = psapi.NewProc("EnumProcesses")

	// renamePath is a test seam for quarantine failure handling.
	renamePath = os.Rename
)

func main() {
	exePath, err := os.Executable()
	if err != nil {
		fatal("", "cannot determine launcher path: "+err.Error())
		return
	}

	// Resolve symlinks so the root is the real program directory.
	if resolved, err := filepath.EvalSymlinks(exePath); err == nil {
		exePath = resolved
	}
	exePath, err = filepath.Abs(exePath)
	if err != nil {
		fatal("", "cannot resolve launcher path: "+err.Error())
		return
	}

	root := filepath.Dir(exePath)
	logPath := filepath.Join(root, "data", "logs", "launcher.log")
	desktopPath := filepath.Join(root, desktopExeName)
	dataRoot := filepath.Join(root, "data")
	homeRoot := filepath.Join(dataRoot, "home")
	runeRoot := filepath.Join(dataRoot, "rune")

	for _, dir := range []string{
		dataRoot,
		filepath.Join(dataRoot, "logs"),
		filepath.Join(dataRoot, "data", "opencode"),
		filepath.Join(dataRoot, "config", "opencode"),
		filepath.Join(dataRoot, "cache"),
		filepath.Join(dataRoot, "state"),
		filepath.Join(dataRoot, "tmp"),
		homeRoot,
		filepath.Join(homeRoot, "AppData", "Roaming"),
		filepath.Join(homeRoot, "AppData", "Local"),
		filepath.Join(homeRoot, "AppData", "LocalLow"),
		filepath.Join(homeRoot, "Documents"),
		filepath.Join(homeRoot, "Desktop"),
		runeRoot,
		filepath.Join(runeRoot, "config"),
		filepath.Join(runeRoot, "data"),
		filepath.Join(runeRoot, "cache"),
		filepath.Join(runeRoot, "state"),
		filepath.Join(runeRoot, "logs"),
	} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			fatal(logPath, "cannot create directory "+dir+": "+err.Error())
			return
		}
	}

	for _, required := range []string{desktopExeName, desktopDLLName} {
		if _, err := os.Stat(filepath.Join(root, required)); err != nil {
			fatal(logPath, fmt.Sprintf("cannot find %s next to the launcher: %v", required, err))
			return
		}
	}

	appVersion := expectedVersion(root)
	port, err := prepareServicePort(root, dataRoot, appVersion, logPath)
	if err != nil {
		fatal(logPath, "cannot prepare the portable service port: "+err.Error())
		return
	}

	overrides := map[string]string{
		"RUNE_DIRS_ROOT":              runeRoot,
		"XDG_DATA_HOME":               filepath.Join(dataRoot, "data"),
		"XDG_CONFIG_HOME":             filepath.Join(dataRoot, "config"),
		"XDG_CACHE_HOME":              filepath.Join(dataRoot, "cache"),
		"XDG_STATE_HOME":              filepath.Join(dataRoot, "state"),
		"OPENCODE_CONFIG_DIR":         filepath.Join(dataRoot, "config", "opencode"),
		"USERPROFILE":                 homeRoot,
		"HOME":                        homeRoot,
		"APPDATA":                     filepath.Join(homeRoot, "AppData", "Roaming"),
		"LOCALAPPDATA":                filepath.Join(homeRoot, "AppData", "Local"),
		"TEMP":                        filepath.Join(dataRoot, "tmp"),
		"TMP":                         filepath.Join(dataRoot, "tmp"),
		"TMPDIR":                      filepath.Join(dataRoot, "tmp"),
		"OPENCODE_DISABLE_AUTOUPDATE": "1",
	}
	env := childEnvironment(overrides)

	logf(logPath, "launcher start: root=%q", root)
	logf(logPath, "desktop=%q args=%q", desktopPath, os.Args[1:])
	if port > 0 {
		logf(logPath, "service port=%d", port)
	} else {
		logf(logPath, "service port left unchanged (live portable instance present)")
	}
	for _, name := range sortedKeys(overrides) {
		logf(logPath, "env %s=%q", name, overrides[name])
	}

	cmd := exec.Command(desktopPath, os.Args[1:]...)
	cmd.Dir = root
	cmd.Env = env

	if err := cmd.Start(); err != nil {
		fatal(logPath, "failed to start "+desktopExeName+": "+err.Error())
		return
	}

	logf(logPath, "started %s pid=%d", desktopExeName, cmd.Process.Pid)
}

// prepareServicePort keeps the sidecar away from the installed app's default
// port (28894) and from other portable copies. A registration is reused only
// when its PID still exists under this root AND /api/info authenticates with
// the recorded password, reports the same version and PID. Anything else
// (another copy's service, dead PID, stale password, stale registration) makes
// the launcher select/update the service port in the config registration.
//
// The existing config file is preserved: fields such as remote routing
// (remote.route), remoteAccepted, password, hostname, cors, env and disabled
// are kept, and only its "port" is updated. The existing configured port is
// preferred when it is still inside the portable range and free; otherwise a
// new free port is selected. This keeps remote access/pairing settings and the
// service password stable across close/reopen/reboot cycles (an installed app
// never rewrites this file either).
//
// When a Desktop/CLI process for this root is already alive the launcher leaves
// both the registration and the config untouched and lets the official
// single-instance mechanism hand the launch over to the running copy.
func prepareServicePort(root, dataRoot, expectedVersion, logPath string) (int, error) {
	registrationPath := serviceRegistrationPath(dataRoot)
	configPath := serviceConfigPath(dataRoot)

	if registration, ok := readServiceRegistration(registrationPath); ok {
		if registration.Port >= servicePortFrom && registration.Port <= servicePortTo && registration.Pid > 0 {
			if exe, err := processImagePath(uint32(registration.Pid)); err == nil && isUnderRoot(exe, root) {
				if expectedVersion != "" && verifyServiceAPI(registration.Port, registration.Password, expectedVersion, registration.Pid) {
					logf(logPath, "reusing verified portable service pid=%d port=%d exe=%q", registration.Pid, registration.Port, exe)
					return registration.Port, nil
				}
				logf(logPath, "registration service verification failed (pid=%d port=%d); selecting a new port", registration.Pid, registration.Port)
			} else {
				logf(logPath, "registration pid=%d is not a live process under this root; selecting a new port", registration.Pid)
			}
		} else {
			logf(logPath, "registration port=%d is outside the portable range or has no pid; selecting a new port", registration.Port)
		}
	}

	if hasLivePortableInstance(root, logPath) {
		logf(logPath, "live portable Desktop/CLI process found; leaving service registration and config untouched")
		return 0, nil
	}

	// A registration that failed validation must not be visible to the app at
	// launch: otherwise the service manager would connect to the other copy's
	// running sidecar even though this launcher picked a new config port.
	if _, err := os.Stat(registrationPath); err == nil {
		if err := quarantineServiceRegistration(registrationPath, logPath); err != nil {
			return 0, fmt.Errorf("cannot quarantine untrusted service registration %q: %w", registrationPath, err)
		}
	}

	chosenPort := 0
	if existingPort, ok := readServicePort(configPath); ok &&
		existingPort >= servicePortFrom && existingPort <= servicePortTo {
		if portFree(existingPort) {
			chosenPort = existingPort
			logf(logPath, "preferring existing service config port=%d (currently free)", existingPort)
		} else {
			logf(logPath, "existing service config port=%d is busy; selecting another free port", existingPort)
		}
	}
	if chosenPort == 0 {
		port, err := findFreePort(servicePortFrom, servicePortTo)
		if err != nil {
			return 0, err
		}
		chosenPort = port
	}
	preserved, err := writeServiceConfigPort(configPath, chosenPort)
	if err != nil {
		return 0, err
	}
	preservedFields := "none"
	if len(preserved) > 0 {
		preservedFields = strings.Join(preserved, ",")
	}
	remotePreserved := false
	passwordPreserved := false
	for _, field := range preserved {
		switch field {
		case "remote":
			remotePreserved = true
		case "password":
			passwordPreserved = true
		}
	}
	logf(logPath, "service port=%d written to %q (preserved existing config fields: %s; remote=%t password=%t)", chosenPort, configPath, preservedFields, remotePreserved, passwordPreserved)
	return chosenPort, nil
}

// serviceRegistrationPath is the sidecar registration written by the CLI
// ({id,version,url,pid,password}) under XDG_STATE_HOME.
func serviceRegistrationPath(dataRoot string) string {
	return filepath.Join(dataRoot, "state", "opencode", "service.json")
}

// serviceConfigPath is the service configuration under OPENCODE_CONFIG_DIR.
func serviceConfigPath(dataRoot string) string {
	return filepath.Join(dataRoot, "config", "opencode", "service.json")
}

// quarantineServiceRegistration renames an untrusted service registration so
// the sidecar manager starts a fresh service instead of connecting to another
// portable copy. The original file is preserved for diagnostics. The
// quarantine name includes a nanosecond timestamp plus the launcher PID and a
// numeric suffix if needed, so repeated quarantines in the same second never
// overwrite an earlier one.
func quarantineServiceRegistration(path, logPath string) error {
	base := fmt.Sprintf("%s.stale-%s-%d", path, time.Now().Format("20060102T150405.000000000"), os.Getpid())
	for suffix := 0; suffix < 1000; suffix++ {
		quarantine := base
		if suffix > 0 {
			quarantine = fmt.Sprintf("%s-%d", base, suffix)
		}
		if _, err := os.Lstat(quarantine); !os.IsNotExist(err) {
			continue
		}
		if err := renamePath(path, quarantine); err != nil {
			return err
		}
		logf(logPath, "quarantined untrusted service registration -> %q", quarantine)
		return nil
	}
	return fmt.Errorf("cannot find a unique quarantine name for %s", path)
}

type serviceRegistration struct {
	ID       string `json:"id"`
	Version  string `json:"version"`
	URL      string `json:"url"`
	Port     int    `json:"port"`
	Pid      int    `json:"pid"`
	Password string `json:"password"`
}

// readServiceRegistration reads the registration written by the running
// sidecar ({version,url,pid,password}) or a port-only config ({port}).
func readServiceRegistration(path string) (serviceRegistration, bool) {
	content, err := os.ReadFile(path)
	if err != nil {
		return serviceRegistration{}, false
	}
	var registration serviceRegistration
	if err := json.Unmarshal(content, &registration); err != nil {
		return serviceRegistration{}, false
	}
	if registration.Port <= 0 && registration.URL != "" {
		if parsed, err := url.Parse(registration.URL); err == nil {
			if port, err := strconv.Atoi(parsed.Port()); err == nil {
				registration.Port = port
			}
		}
	}
	if registration.Port <= 0 || registration.Port > 65535 {
		return serviceRegistration{}, false
	}
	return registration, true
}

// readServicePort is kept for the config registration and tests.
func readServicePort(path string) (int, bool) {
	registration, ok := readServiceRegistration(path)
	if !ok {
		return 0, false
	}
	return registration.Port, true
}

// expectedVersion reads the bundled CLI version at the portable root. It is
// the version the running sidecar must report before its registration can be
// reused.
func expectedVersion(root string) string {
	content, err := os.ReadFile(filepath.Join(root, "opencode-cli.version"))
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(content))
}

// verifyServiceAPI confirms the listener is this copy's sidecar: Basic auth
// with the recorded password, HTTP 200, matching version and PID.
func verifyServiceAPI(port int, password, expectedVersion string, expectedPid int) bool {
	if port <= 0 || password == "" || expectedVersion == "" {
		return false
	}
	client := &http.Client{Timeout: 500 * time.Millisecond}
	request, err := http.NewRequest(http.MethodGet, fmt.Sprintf("http://127.0.0.1:%d/api/info", port), nil)
	if err != nil {
		return false
	}
	request.SetBasicAuth("opencode", password)
	response, err := client.Do(request)
	if err != nil {
		return false
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return false
	}
	var info struct {
		Version string `json:"version"`
		Pid     int    `json:"pid"`
	}
	if err := json.NewDecoder(response.Body).Decode(&info); err != nil {
		return false
	}
	if info.Version != expectedVersion {
		return false
	}
	if expectedPid > 0 && info.Pid != expectedPid {
		return false
	}
	return true
}

// hasLivePortableInstance reports whether a Desktop (OpenCode-Desktop.exe or
// opencode-desktop.exe) or CLI (opencode-cli.exe) process of this copy is
// alive. The launcher itself and unrelated executables under the same
// directory are ignored.
func hasLivePortableInstance(root, logPath string) bool {
	pids, err := enumProcesses()
	if err != nil {
		logf(logPath, "process enumeration failed: %v", err)
		return false
	}
	self := uint32(os.Getpid())
	for _, pid := range pids {
		if pid == 0 || pid == self {
			continue
		}
		exe, err := processImagePath(pid)
		if err != nil || !isUnderRoot(exe, root) {
			continue
		}
		switch strings.ToLower(filepath.Base(exe)) {
		case "opencode-desktop.exe", "opencode-cli.exe":
			return true
		}
	}
	return false
}

func enumProcesses() ([]uint32, error) {
	buffer := make([]uint32, 4096)
	var needed uint32
	result, _, callErr := procEnumProcesses.Call(
		uintptr(unsafe.Pointer(&buffer[0])),
		uintptr(len(buffer)*4),
		uintptr(unsafe.Pointer(&needed)),
	)
	if result == 0 {
		if callErr != nil {
			return nil, callErr
		}
		return nil, fmt.Errorf("EnumProcesses failed")
	}
	count := int(needed / 4)
	if count > len(buffer) {
		count = len(buffer)
	}
	return buffer[:count], nil
}

func processImagePath(pid uint32) (string, error) {
	handle, err := syscall.OpenProcess(processQueryLimitedInformation, false, pid)
	if err != nil {
		return "", err
	}
	defer syscall.CloseHandle(handle)
	buffer := make([]uint16, 32768)
	size := uint32(len(buffer))
	result, _, callErr := procQueryFullProcessImageNameW.Call(
		uintptr(handle),
		0,
		uintptr(unsafe.Pointer(&buffer[0])),
		uintptr(unsafe.Pointer(&size)),
	)
	if result == 0 {
		if callErr != nil {
			return "", callErr
		}
		return "", fmt.Errorf("QueryFullProcessImageNameW failed for pid %d", pid)
	}
	return syscall.UTF16ToString(buffer[:size]), nil
}

func isUnderRoot(path, root string) bool {
	path = strings.ToLower(filepath.Clean(path))
	root = strings.ToLower(filepath.Clean(root))
	if path == "" || root == "" {
		return false
	}
	return path == root || strings.HasPrefix(path, root+string(os.PathSeparator))
}

// portListening reports whether something accepts TCP connections on the
// loopback port. The service only listens on 127.0.0.1.
func portListening(port int) bool {
	conn, err := net.DialTimeout("tcp", net.JoinHostPort("127.0.0.1", strconv.Itoa(port)), 300*time.Millisecond)
	if err != nil {
		return false
	}
	_ = conn.Close()
	return true
}

func portFree(port int) bool {
	listener, err := net.Listen("tcp", net.JoinHostPort("127.0.0.1", strconv.Itoa(port)))
	if err != nil {
		return false
	}
	_ = listener.Close()
	return true
}

func findFreePort(from, to int) (int, error) {
	for port := from; port <= to; port++ {
		if portFree(port) {
			return port, nil
		}
	}
	return 0, fmt.Errorf("no free TCP port in %d-%d", from, to)
}

// readServiceConfigObject reads an existing service config as a generic JSON
// object. Invalid JSON, non-object JSON (null/array/scalar) and unreadable
// files are reported as absent so the caller can start from an empty object.
func readServiceConfigObject(path string) (map[string]interface{}, bool) {
	content, err := os.ReadFile(path)
	if err != nil {
		return nil, false
	}
	decoder := json.NewDecoder(strings.NewReader(string(content)))
	decoder.UseNumber()
	var obj map[string]interface{}
	if err := decoder.Decode(&obj); err != nil || obj == nil {
		return nil, false
	}
	var trailing interface{}
	if err := decoder.Decode(&trailing); err != io.EOF {
		return nil, false
	}
	return obj, true
}

// writeServiceConfigPort updates only the "port" field of the service config.
// All existing fields (remote/remoteAccepted/password/hostname/cors/env/
// disabled and any unknown fields) are preserved verbatim; a missing or
// invalid config becomes {"port": N}. It returns the sorted list of preserved
// non-port top-level fields for logging. The file is written via a temp file
// in the same directory and renamed into place with mode 0644.
func writeServiceConfigPort(path string, port int) ([]string, error) {
	obj, ok := readServiceConfigObject(path)
	preserved := make([]string, 0)
	if !ok {
		obj = map[string]interface{}{}
	} else {
		for key := range obj {
			if key == "port" {
				continue
			}
			preserved = append(preserved, key)
		}
		sort.Strings(preserved)
	}
	obj["port"] = port
	content, err := json.MarshalIndent(obj, "", "  ")
	if err != nil {
		return nil, err
	}
	content = append(content, '\n')
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, err
	}
	tmp, err := os.CreateTemp(dir, "service.json.tmp-*")
	if err != nil {
		return nil, err
	}
	tmpName := tmp.Name()
	cleanup := true
	defer func() {
		if cleanup {
			_ = os.Remove(tmpName)
		}
	}()
	if _, err := tmp.Write(content); err != nil {
		_ = tmp.Close()
		return nil, err
	}
	if err := tmp.Close(); err != nil {
		return nil, err
	}
	if err := os.Chmod(tmpName, 0o644); err != nil {
		return nil, err
	}
	if err := os.Rename(tmpName, path); err != nil {
		return nil, err
	}
	cleanup = false
	return preserved, nil
}

// shouldScrubEnv reports whether an inherited environment variable could
// redirect OpenCode/Rune directories or leak another session's server.
func shouldScrubEnv(name string) bool {
	upper := strings.ToUpper(name)
	return strings.HasPrefix(upper, "OPENCODE") ||
		strings.HasPrefix(upper, "RUNE") ||
		strings.HasPrefix(upper, "XDG_")
}

// childEnvironment returns the current environment with inherited OpenCode,
// Rune and XDG variables removed and the portable overrides applied. Windows
// environment variable names are case-insensitive, so existing entries are
// matched case-insensitively and replaced instead of duplicated.
func childEnvironment(overrides map[string]string) []string {
	normalized := make(map[string]string, len(overrides))
	for name, value := range overrides {
		normalized[strings.ToUpper(name)] = value
	}

	env := os.Environ()
	out := make([]string, 0, len(env)+len(overrides))
	for _, entry := range env {
		name := entry
		if i := strings.IndexByte(entry, '='); i >= 0 {
			name = entry[:i]
		}
		upper := strings.ToUpper(name)
		if _, replaced := normalized[upper]; replaced {
			continue
		}
		if shouldScrubEnv(name) {
			continue
		}
		out = append(out, entry)
	}
	for _, name := range sortedKeys(normalized) {
		out = append(out, name+"="+normalized[name])
	}
	return out
}

func sortedKeys(m map[string]string) []string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	// Deterministic logging for a handful of entries.
	for i := 1; i < len(keys); i++ {
		for j := i; j > 0 && keys[j] < keys[j-1]; j-- {
			keys[j], keys[j-1] = keys[j-1], keys[j]
		}
	}
	return keys
}

func logf(path, format string, args ...interface{}) {
	if path == "" {
		return
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return
	}
	defer f.Close()
	line := fmt.Sprintf("%s %s\r\n", time.Now().Format(time.RFC3339), fmt.Sprintf(format, args...))
	_, _ = f.WriteString(line)
}

func fatal(logPath, message string) {
	logf(logPath, "ERROR: %s", message)
	showMessageBox(message)
}

func showMessageBox(message string) {
	text, err := syscall.UTF16PtrFromString(title + "\r\n\r\n" + message)
	if err != nil {
		return
	}
	caption, err := syscall.UTF16PtrFromString(title)
	if err != nil {
		return
	}
	const mbOK = 0x00000000
	const mbIconError = 0x00000010
	_, _, _ = procMessageBoxW.Call(
		0,
		uintptr(unsafe.Pointer(text)),
		uintptr(unsafe.Pointer(caption)),
		mbOK|mbIconError,
	)
}
