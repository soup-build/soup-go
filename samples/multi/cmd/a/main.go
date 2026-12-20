package main

import (
	"fmt"

	"example.com/multi/fastsum"
	"example.com/multi/greet"
)

func banner() string { return greet.Hello("a") }

func main() {
	fmt.Println(banner())
	fmt.Println(greet.Templates(), greet.AllTemplates(), greet.Data())
	fmt.Println(fastsum.Impl, fastsum.Sum([]uint64{40, 2}))
}
