package textutil

import "testing"

func TestReverse(t *testing.T) {
	if got := Reverse("soup"); got != "puos" {
		t.Fatalf("Reverse = %q", got)
	}
}
