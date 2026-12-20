package textutil_test

import (
	"strings"
	"testing"

	"example.com/multi/greet"
	"example.com/multi/internal/textutil"
)

func TestGreetSeesTestVariant(t *testing.T) {
	restore := textutil.SetShoutSuffix("?!")
	defer restore()
	got := greet.Loud("gopher")
	if !strings.HasSuffix(got, "?!") {
		t.Fatalf("greet did not use the test variant of textutil: %q", got)
	}
}
