package main

import "testing"

// A test in a main package: the package is recompiled as a library for its own test binary.
func TestBanner(t *testing.T) {
	if got := banner(); got != "Hello, a!" {
		t.Fatalf("banner = %q", got)
	}
}
