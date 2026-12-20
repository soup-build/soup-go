package main

import (
	"fmt"
	"os"

	"example.com/multi/greet"
	"example.com/multi/internal/textutil"
)

func main() {
	name := "b"
	if len(os.Args) > 1 {
		name = os.Args[1]
	}
	s, err := greet.Styled("casual", name)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	fmt.Println(s)
	fmt.Println(greet.Loud(name), textutil.Reverse(name+"!"))
}
