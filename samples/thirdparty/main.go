// A program that depends on modules from the module cache, one of them with assembly.
package main

import (
	"fmt"

	"github.com/cespare/xxhash/v2"
	"github.com/google/uuid"
	"golang.org/x/text/cases"
	"golang.org/x/text/language"
)

func main() {
	id := uuid.NewSHA1(uuid.NameSpaceDNS, []byte("soup-go.example.com"))
	fmt.Println(id)
	fmt.Printf("%016x\n", xxhash.Sum64String("Hello World, Soup Style!"))
	fmt.Println(cases.Title(language.English).String("third party modules"))
}
