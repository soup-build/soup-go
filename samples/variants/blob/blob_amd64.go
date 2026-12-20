package blob

// Source says where Value comes from.
const Source = "syso"

// Value returns the number stored in the object file. Implemented in blob_amd64.s.
func Value() uint64
