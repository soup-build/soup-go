package fastsum

import "testing"

func TestSum(t *testing.T) {
	if got := Sum([]uint64{1, 2, 3, 4}); got != 10 {
		t.Fatalf("Sum = %d", got)
	}
	if got := Sum(nil); got != 0 {
		t.Fatalf("Sum(nil) = %d", got)
	}
}
