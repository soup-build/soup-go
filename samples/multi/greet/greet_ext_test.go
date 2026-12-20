package greet_test

import (
	"testing"

	"example.com/multi/greet"
)

func TestStyled(t *testing.T) {
	got, err := greet.Styled("formal", "Soup")
	if err != nil || got != "Dear Soup," {
		t.Fatalf("Styled = %q, %v", got, err)
	}
}
