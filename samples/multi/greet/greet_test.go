package greet

import (
	_ "embed"
	"os"
	"path/filepath"
	"testing"
)

//go:embed testdata/golden.txt
var golden string

func TestHello(t *testing.T) {
	if got := Hello("Soup"); got != "Hello, Soup!" {
		t.Fatalf("Hello = %q", got)
	}
}

func TestEmbeds(t *testing.T) {
	if len(Templates()) != 2 || len(AllTemplates()) != 3 || len(Data()) != 2 {
		t.Fatalf("embeds: %v %v %v", Templates(), AllTemplates(), Data())
	}
	if golden != "golden\n" {
		t.Fatalf("test embed = %q", golden)
	}
}

func TestWorkingDirectoryAndTemp(t *testing.T) {
	// go test runs the binary in the package directory.
	if _, err := os.Stat("testdata/golden.txt"); err != nil {
		t.Fatal(err)
	}
	p := filepath.Join(t.TempDir(), "scratch.txt")
	if err := os.WriteFile(p, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
}
