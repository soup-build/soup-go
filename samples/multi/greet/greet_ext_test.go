package greet_test

import (
	_ "embed"
	"testing"

	"example.com/multi/greet"
)

// An embed that only exists in the external test package.
//
//go:embed testdata/external.txt
var external string

func TestStyled(t *testing.T) {
	got, err := greet.Styled("formal", "Soup")
	if err != nil || got != "Dear Soup," {
		t.Fatalf("Styled = %q, %v", got, err)
	}
}

func TestExternalEmbed(t *testing.T) {
	if external != "external\n" {
		t.Fatalf("external test embed = %q", external)
	}
}
