package checked

import (
	"flag"
	"os"
	"path/filepath"
	"regexp"
	"testing"
)

// The recipe's Tests.Environment, Tests.Arguments and Tests.Timeout reach the test.
// (So this fails under plain `go test`, which knows nothing of the recipe.)
func TestRecipeOptions(t *testing.T) {
	if got := os.Getenv("SOUP_GO_SAMPLE"); got != "from the recipe" {
		t.Errorf("SOUP_GO_SAMPLE = %q, want the value of Tests.Environment", got)
	}
	if !testing.Short() {
		t.Error("-test.short is not set: Tests.Arguments did not reach the test")
	}
	if got := flag.Lookup("test.timeout").Value.String(); got != "1m30s" {
		t.Errorf("-test.timeout = %s, want 1m30s from Tests.Timeout", got)
	}
}

// The build compiles for the baseline instruction set whatever the machine can do.
func TestLevel(t *testing.T) {
	if Level != "baseline" {
		t.Errorf("Level = %q", Level)
	}
}

// Every run under Soup starts with an empty, private temporary directory and an empty HOME,
// whatever the run before left behind. Skipped anywhere else (plain `go test`): the test
// leaves read-only files in both directories.
func TestScratchDirectories(t *testing.T) {
	tmp := os.TempDir()
	home, err := os.UserHomeDir()
	if err != nil {
		t.Fatal(err)
	}
	own := regexp.MustCompile(`/sg([0-9a-f]{8}|[0-9a-f]{16})$`)
	scratch := regexp.MustCompile(`/t/([0-9a-f]{8}|[0-9a-f]{16})/?$`)
	if os.Getenv("SOUP_GO_SAMPLE") == "" {
		t.Skip("not run by Soup")
	}
	if !own.MatchString(tmp) || !scratch.MatchString(home) {
		t.Fatalf("TMPDIR = %s, HOME = %s: want directories of this test's own", tmp, home)
	}
	info, err := os.Stat(tmp)
	if err != nil {
		t.Fatal(err)
	}
	if mode := info.Mode().Perm(); mode != 0o700 {
		t.Errorf("TMPDIR has mode %o, want 700", mode)
	}
	for _, dir := range []string{tmp, home} {
		entries, err := os.ReadDir(dir)
		if err != nil {
			t.Fatal(err)
		}
		if len(entries) != 0 {
			t.Errorf("%s is not empty at the start of the run: %v", dir, entries)
		}
		// Leave something behind, read-only like a module cache
		left := filepath.Join(dir, "left-behind", "deep")
		if err := os.MkdirAll(left, 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(left, "file"), []byte("x"), 0o444); err != nil {
			t.Fatal(err)
		}
		if err := os.Chmod(left, 0o555); err != nil {
			t.Fatal(err)
		}
		if err := os.Chmod(filepath.Dir(left), 0o555); err != nil {
			t.Fatal(err)
		}
	}
}
