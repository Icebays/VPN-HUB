package vpnhubcore

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// What the runtime dies of ends up in crash.log, for the next start to tell.
func TestCrashLog(t *testing.T) {
	if dir := os.Getenv("CRASH_DIR"); dir != "" {
		keepCrash(dir)
		done := make(chan bool)
		go func() { panic("lost") }()
		<-done
	}
	dir := t.TempDir()
	cmd := exec.Command(os.Args[0], "-test.run=TestCrashLog")
	cmd.Env = append(os.Environ(), "CRASH_DIR="+dir)
	if cmd.Run() == nil {
		t.Fatal("did not crash")
	}
	b, _ := os.ReadFile(filepath.Join(dir, "crash.log"))
	if !strings.HasPrefix(string(b), "panic: lost") {
		t.Fatalf("crash.log: %q", b)
	}
}
