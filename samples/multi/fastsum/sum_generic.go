//go:build !amd64

package fastsum

// Sum adds the values.
func Sum(xs []uint64) uint64 {
	var t uint64
	for _, x := range xs {
		t += x
	}
	return t
}

// Impl names the implementation in use.
const Impl = "generic"
