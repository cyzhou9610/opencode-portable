// OpenCode Desktop portable launcher.
//
// Locates the portable root from its own executable path, prepares the portable
// home/appdata tree, picks a service port that cannot collide with an installed
// OpenCode (which defaults to 28894), and starts OpenCode-Desktop.exe with the
// original command line arguments.
//
// Environment for the child process:
//   - OPENCODE_DESKTOP_TEST_ROOT redirects userData and the XDG paths.
//   - USERPROFILE/HOME/APPDATA/LOCALAPPDATA keep Electron and the service
//     registration inside the portable tree. On Windows the app deletes
//     XDG_STATE_HOME, so the service registration falls back to
//     %USERPROFILE%\.local\state; without these overrides it would write into
//     the real user profile and could find/replace the installed app's service.
//   - a free port is written to <root>\data\config\opencode\service.json so the
//     sidecar never binds the installed app's 28894.
//
// The launcher is a Windows GUI binary (built with -H windowsgui), so it never
// opens a console window. Failures are written to data\logs\launcher.log and
// reported with a MessageBoxW dialog.
package main

import (
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

const (
	desktopExeName  = "OpenCode-Desktop.exe"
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
	configRoot := filepath.Join(dataRoot, "config", "opencode")

	// Electron fails with "Failed to get 'appData' path" unless the redirected
	// profile directories exist. The state directory is where the service
	// registration lands after the app deletes XDG_STATE_HOME on Windows.
	for _, dir := range []string{
		dataRoot,
		filepath.Join(dataRoot, "logs"),
		filepath.Join(dataRoot, "desktop"),
		homeRoot,
		filepath.Join(homeRoot, "AppData", "Roaming"),
		filepath.Join(homeRoot, "AppData", "Local"),
		filepath.Join(homeRoot, "AppData", "LocalLow"),
		filepath.Join(homeRoot, "Documents"),
		filepath.Join(homeRoot, "Desktop"),
		filepath.Join(homeRoot, ".local", "state", "opencode"),
		configRoot,
	} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			fatal(logPath, "cannot create directory "+dir+": "+err.Error())
			return
		}
	}

	if _, err := os.Stat(desktopPath); err != nil {
		fatal(logPath, fmt.Sprintf("cannot find %s next to the launcher: %v", desktopExeName, err))
		return
	}

	if err := ensureOnboardingSettings(dataRoot, logPath); err != nil {
		fatal(logPath, "cannot prepare first-launch settings: "+err.Error())
		return
	}

	appVersion := expectedVersion(root)
	port, err := prepareServicePort(root, dataRoot, homeRoot, configRoot, appVersion, logPath)
	if err != nil {
		fatal(logPath, "cannot prepare the portable service port: "+err.Error())
		return
	}

	overrides := map[string]string{
		"OPENCODE_DESKTOP_TEST_ROOT":                     dataRoot,
		"OPENCODE_DESKTOP_DISABLE_PROTOCOL_REGISTRATION": "1",
		"USERPROFILE":  homeRoot,
		"HOME":         homeRoot,
		"APPDATA":      filepath.Join(homeRoot, "AppData", "Roaming"),
		"LOCALAPPDATA": filepath.Join(homeRoot, "AppData", "Local"),
	}
	env := childEnvironment(overrides)

	logf(logPath, "launcher start: root=%q", root)
	logf(logPath, "desktop=%q args=%q", desktopPath, os.Args[1:])
	logf(logPath, "service port=%d", port)
	for _, name := range sortedKeys(overrides) {
		logf(logPath, "env %s=%q", name, overrides[name])
	}

	cmd := exec.Command(desktopPath, os.Args[1:]...)
	cmd.Dir = root
	cmd.Env = env
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}

	if err := cmd.Start(); err != nil {
		fatal(logPath, "failed to start "+desktopExeName+": "+err.Error())
		return
	}

	logf(logPath, "started %s pid=%d", desktopExeName, cmd.Process.Pid)
}

// ensureOnboardingSettings writes the official first-launch flag before the
// first start. Without it, a fresh userData shows the onboarding screen (and a
// white window during its first render); the official store reads the boolean
// from opencode.settings and skips onboarding when it is true. An existing file
// is never overwritten, so user settings and later app-written fields survive.
func ensureOnboardingSettings(dataRoot, logPath string) error {
	path := filepath.Join(dataRoot, "desktop", "opencode.settings")
	if _, err := os.Stat(path); err == nil {
		return nil
	}
	content, err := json.MarshalIndent(map[string]bool{"firstLaunchOnboardingComplete": true}, "", "\t")
	if err != nil {
		return err
	}
	content = append(content, '\n')
	if err := os.WriteFile(path, content, 0o644); err != nil {
		return err
	}
	logf(logPath, "wrote first-launch settings to %q", path)
	return nil
}

// prepareServicePort keeps the sidecar away from the installed app's default
// port (28894) and from other portable copies. A registration is reused only
// when its PID still exists under this root AND /api/info authenticates with
// the recorded password, reports the same version and PID. Anything else
// (another copy's service, dead PID, stale password, stale registration) makes
// the launcher pick a fresh port and rewrite the config registration.
//
// A userData lockfile only blocks port changes when a Desktop/CLI process for
// this root is actually alive; a stale lockfile is ignored.
func prepareServicePort(root, dataRoot, homeRoot, configRoot, expectedVersion, logPath string) (int, error) {
	lockfile := filepath.Join(dataRoot, "desktop", "lockfile")
	if _, err := os.Stat(lockfile); err == nil {
		if hasLivePortableInstance(root, logPath) {
			logf(logPath, "userData lockfile and live portable process; leaving service configuration untouched")
			return 0, nil
		}
		logf(logPath, "stale userData lockfile ignored; selecting a service port")
	}

	homeService := filepath.Join(homeRoot, ".local", "state", "opencode", "service.json")
	configService := filepath.Join(configRoot, "service.json")

	if registration, ok := readServiceRegistration(homeService); ok {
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

	// A registration that failed validation must not be visible to the app at
	// launch: otherwise the service manager would connect to the other copy's
	// running sidecar even though this launcher picked a new config port.
	if _, err := os.Stat(homeService); err == nil {
		if err := quarantineServiceRegistration(homeService, logPath); err != nil {
			logf(logPath, "cannot quarantine untrusted registration: %v", err)
		}
	}

	port, err := findFreePort(servicePortFrom, servicePortTo)
	if err != nil {
		return 0, err
	}
	if err := writeServicePortOnly(configService, port); err != nil {
		return 0, err
	}
	logf(logPath, "service port=%d written to %q", port, configService)
	return port, nil
}

// quarantineServiceRegistration renames an untrusted service registration so
// the sidecar manager starts a fresh service instead of connecting to another
// portable copy. The original file is preserved for diagnostics.
func quarantineServiceRegistration(path, logPath string) error {
	quarantine := fmt.Sprintf("%s.stale-%s", path, time.Now().Format("20060102T150405"))
	if err := os.Rename(path, quarantine); err != nil {
		return err
	}
	logf(logPath, "quarantined untrusted service registration -> %q", quarantine)
	return nil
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
// sidecar ({version,url,pid,password}) or the launcher's config ({port}).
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

// expectedVersion reads the bundled CLI version. It is the version the running
// sidecar must report before its registration can be reused.
func expectedVersion(root string) string {
	content, err := os.ReadFile(filepath.Join(root, "resources", "opencode-cli.version"))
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

// hasLivePortableInstance reports whether a Desktop or CLI process of this
// copy is alive. The launcher itself and unrelated executables under the same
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

func findFreePort(from, to int) (int, error) {
	for port := from; port <= to; port++ {
		listener, err := net.Listen("tcp", net.JoinHostPort("127.0.0.1", strconv.Itoa(port)))
		if err != nil {
			continue
		}
		_ = listener.Close()
		return port, nil
	}
	return 0, fmt.Errorf("no free TCP port in %d-%d", from, to)
}

// writeServicePortOnly replaces the config registration with an object that
// carries only the chosen port. Passwords and remote routing from another
// installation must never be reused; the sidecar generates a fresh password
// when it starts.
func writeServicePortOnly(path string, port int) error {
	content, err := json.MarshalIndent(map[string]int{"port": port}, "", "  ")
	if err != nil {
		return err
	}
	content = append(content, '\n')
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return os.WriteFile(path, content, 0o644)
}

// childEnvironment returns the current environment with the portable overrides
// applied. Windows environment variable names are case-insensitive, so existing
// entries are matched case-insensitively and replaced instead of duplicated.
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
		if _, replaced := normalized[strings.ToUpper(name)]; replaced {
			continue
		}
		out = append(out, entry)
	}
	for name, value := range normalized {
		out = append(out, name+"="+value)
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
