package main

import (
	"fmt"

	"example.com/multi/fastsum"
	"example.com/multi/greet"
)

func main() {
	fmt.Println(greet.Hello("a"))
	fmt.Println(greet.Templates(), greet.AllTemplates(), greet.Data())
	fmt.Println(fastsum.Impl, fastsum.Sum([]uint64{40, 2}))
}
