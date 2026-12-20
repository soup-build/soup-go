package fastsum

// Sum adds the values. Implemented in sum_amd64.s.
//
//go:noescape
func Sum(xs []uint64) uint64

// Impl names the implementation in use.
const Impl = "asm"
