// A program built from its vendor directory, as `go build` does when a module has one.
package main

import (
	"fmt"

	"example.com/dep"
)

func main() {
	fmt.Println(dep.Message())
}
