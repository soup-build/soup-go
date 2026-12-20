// Package dep is a stand-in for a third-party module. The build does not use this copy
// while the vendor directory exists.
package dep

// Message returns a greeting.
func Message() string { return "hello from the replaced module" }
