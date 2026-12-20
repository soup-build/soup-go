//go:build !amd64

package blob

// Source says where Value comes from.
const Source = "go"

// Value returns the number the object file holds on amd64.
func Value() uint64 { return 20261220 }
