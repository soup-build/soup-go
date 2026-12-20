// A program whose output depends on a build tag and on a prebuilt object file.
package main

import (
	"fmt"

	"example.com/variants/blob"
)

func main() {
	fmt.Printf("flavor: %s\n", flavor())
	fmt.Printf("blob: %d (%s)\n", blob.Value(), blob.Source)
}
