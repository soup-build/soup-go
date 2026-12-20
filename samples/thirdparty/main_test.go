package main

import (
	"testing"

	"github.com/cespare/xxhash/v2"
)

func TestHash(t *testing.T) {
	if xxhash.Sum64String("") != 0xef46db3751d8e999 {
		t.Fatal("unexpected hash of the empty string")
	}
}
