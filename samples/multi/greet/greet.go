// Package greet builds greetings from embedded templates.
package greet

import (
	"embed"
	"fmt"
	"io/fs"
	"sort"
	"strings"

	"example.com/multi/internal/textutil"
)

//go:embed greeting.txt
var greeting string

//go:embed templates
var templates embed.FS

//go:embed all:templates
var allTemplates embed.FS

//go:embed data/*.json
var data embed.FS

// Hello returns the default greeting.
func Hello(name string) string {
	return strings.TrimSpace(fmt.Sprintf(greeting, name))
}

// Loud returns a shouted greeting.
func Loud(name string) string {
	return textutil.Shout(Hello(name))
}

// Styled returns the greeting for a named template.
func Styled(style, name string) (string, error) {
	b, err := templates.ReadFile("templates/" + style + ".txt")
	if err != nil {
		return "", err
	}
	return strings.TrimSpace(fmt.Sprintf(string(b), name)), nil
}

func list(fsys fs.FS, dir string) []string {
	entries, err := fs.ReadDir(fsys, dir)
	if err != nil {
		panic(err)
	}
	var names []string
	for _, e := range entries {
		names = append(names, e.Name())
	}
	sort.Strings(names)
	return names
}

// Templates lists the embedded templates (without hidden ones).
func Templates() []string { return list(templates, "templates") }

// AllTemplates lists every embedded template file.
func AllTemplates() []string { return list(allTemplates, "templates") }

// Data lists the embedded data files.
func Data() []string { return list(data, "data") }
