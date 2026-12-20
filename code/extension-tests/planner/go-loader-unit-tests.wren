// <copyright file="go-loader-unit-tests.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "../../extension/planner/go-loader" for GoLoader
import "../../test/assert" for Assert

class GoLoaderUnitTests {
	construct new() {
	}

	RunTests() {
		System.print("GoLoaderUnitTests.Arguments")
		this.Arguments()
		System.print("GoLoaderUnitTests.Arguments_TestsAndTags")
		this.Arguments_TestsAndTags()
		System.print("GoLoaderUnitTests.Template")
		this.Template()
		System.print("GoLoaderUnitTests.Fingerprint_Stable")
		this.Fingerprint_Stable()
		System.print("GoLoaderUnitTests.Fingerprint_Changes")
		this.Fingerprint_Changes()
		System.print("GoLoaderUnitTests.Fingerprint_Skips")
		this.Fingerprint_Skips()
		System.print("GoLoaderUnitTests.Unescape")
		this.Unescape()
		System.print("GoLoaderUnitTests.Decode")
		this.Decode()
	}

	Config() {
		return {
			"TargetDirectory": "/(TARGET_x)/",
			"PackageDirectory": "/(PACKAGE_x)/",
			"GoExecutable": "/go/bin/go",
			"ModCache": "/mod/",
			"GOOS": "linux",
			"GOARCH": "amd64",
			"Tags": [],
			"Packages": ["./..."],
			"TestsBuild": false,
		}
	}

	Arguments() {
		var config = this.Config()
		Assert.ListEqual(
			[
				"-u", "HOME", "-u", "XDG_CONFIG_HOME",
				"GOENV=off",
				"GOCACHE=/(TARGET_x)/gocache-list",
				"GOMODCACHE=/mod/",
				"GOFLAGS=-mod=readonly -buildvcs=false",
				"GOPROXY=off",
				"GOTOOLCHAIN=local",
				"GOWORK=off",
				"CGO_ENABLED=0",
				"GOOS=linux",
				"GOARCH=amd64",
				"SOUP_GO_FINGERPRINT=3:0000abcd",
				"/go/bin/go",
				"list",
				"-deps",
				"-f",
				GoLoader.Template("/(PACKAGE_x)/", "/(TARGET_x)/"),
				"--",
				"./...",
			],
			GoLoader.Arguments(config, "3:0000abcd"))
	}

	Arguments_TestsAndTags() {
		var config = this.Config()
		config["TestsBuild"] = true
		config["Tags"] = ["integration", "netgo"]
		config["Packages"] = ["./cmd/...", "./internal/..."]
		var arguments = GoLoader.Arguments(config, "0:0")
		Assert.ListEqual(
			["/go/bin/go", "list", "-deps", "-test", "-tags", "integration,netgo", "-f"],
			arguments[15..21])
		Assert.ListEqual(["--", "./cmd/...", "./internal/..."], arguments[23..-1])
	}

	Template() {
		var template = GoLoader.Template("/(PACKAGE_x)/", "/(TARGET_x)/")
		Assert.True(template.startsWith("'{{.ImportPath}}': { Root: '{{urlquery `/(PACKAGE_x)/`}}', Target: '{{urlquery `/(TARGET_x)/`}}', Dir: '{{urlquery .Dir}}', "))
		Assert.True(template.endsWith(" }"))
		// Separators only between items: SML rejects a trailing comma
		Assert.True(template.contains("GoFiles: [{{range $index, $item := .GoFiles}}{{if $index}}, {{end}}'{{urlquery $item}}'{{end}}]"))
		Assert.True(template.contains("Imports: [{{range $index, $item := .Imports}}{{if $index}}, {{end}}'{{print $item}}'{{end}}]"))
		Assert.True(template.contains("GoVersion: '{{if .Module}}{{.Module.GoVersion}}{{end}}'"))
		Assert.True(template.contains("MainModule: {{if .Module}}{{.Module.Main}}{{else}}false{{end}}"))
		// Deps only for what gets linked
		Assert.True(template.contains("Deps: [{{if and (eq .Name \"main\") (not .ForTest)}}"))
		Assert.True(template.contains("DefaultGODEBUG: '{{urlquery .DefaultGODEBUG}}'"))
		Assert.False(template.contains(",]"))
		Assert.False(template.contains("\n"))
	}

	Fingerprint_Stable() {
		var first = GoLoader.Fingerprint(["go.mod", "main.go", { "pkg": ["a.go", "b.go"], "cmd": ["main.go"] }])
		// The same tree with tables and lists filled in another order
		var second = GoLoader.Fingerprint(["main.go", "go.mod", { "cmd": ["main.go"], "pkg": ["b.go", "a.go"] }])
		Assert.Equal(first, second)
		Assert.True(first.startsWith("5:"))
		Assert.Equal("0:811c9dc5", GoLoader.Fingerprint([]))
	}

	Fingerprint_Changes() {
		var base = GoLoader.Fingerprint(["go.mod", { "pkg": ["a.go"], "assets": ["logo.png"] }])
		// A new Go file
		Assert.False(base == GoLoader.Fingerprint(["go.mod", { "pkg": ["a.go", "b.go"], "assets": ["logo.png"] }]))
		// A renamed file
		Assert.False(base == GoLoader.Fingerprint(["go.mod", { "pkg": ["c.go"], "assets": ["logo.png"] }]))
		// A new file that can only matter as an embed
		Assert.False(base == GoLoader.Fingerprint(["go.mod", { "pkg": ["a.go"], "assets": ["logo.png", "new.png"] }]))
		// A file moved to another directory
		Assert.False(base == GoLoader.Fingerprint(["go.mod", "a.go", { "pkg": [], "assets": ["logo.png"] }]))
		Assert.False(
			GoLoader.Fingerprint([{ "a": ["b"], "c": [] }]) == GoLoader.Fingerprint([{ "a": [], "c": ["b"] }]))
	}

	Fingerprint_Skips() {
		var base = GoLoader.Fingerprint(["go.mod", { "pkg": ["a.go"] }])
		Assert.Equal(base, GoLoader.Fingerprint(["go.mod", {
			"pkg": ["a.go"],
			".git": ["HEAD", { "objects": ["x"] }],
			"node_modules": [{ "left-pad": ["index.js"] }],
		}]))
		// A Soup target directory inside the package: found by its ".soup" directory
		Assert.Equal(base, GoLoader.Fingerprint(["go.mod", {
			"pkg": ["a.go"],
			"out": [{ "go": [{ "local": [{ "x": [{ "1.0.0": [{ "hash": [{ ".soup": ["a.bor"], "obj": ["fmt.a"], "bin": ["x"] }] }] }] }] }] }],
		}]))
		// Hidden files count, only hidden directories are skipped
		Assert.False(base == GoLoader.Fingerprint(["go.mod", ".env", { "pkg": ["a.go"] }]))
	}

	Unescape() {
		Assert.Equal("main.go", GoLoader.Unescape("main.go"))
		Assert.Equal("/home/me/src/pkg", GoLoader.Unescape("\%2Fhome\%2Fme\%2Fsrc\%2Fpkg"))
		Assert.Equal("data/*.json", GoLoader.Unescape("data\%2F\%2A.json"))
		Assert.Equal("all:templates", GoLoader.Unescape("all\%3Atemplates"))
		Assert.Equal("my file+x.txt", GoLoader.Unescape("my+file\%2Bx.txt"))
		Assert.Equal("it's \"q\" \\ back", GoLoader.Unescape("it\%27s+\%22q\%22+\%5C+back"))
		Assert.Equal("naïve ☺.txt", GoLoader.Unescape("na\%C3\%AFve+\%E2\%98\%BA.txt"))
		Assert.Equal("a=1,b=2", GoLoader.Unescape("a\%3D1\%2Cb\%3D2"))
		Assert.Equal("line1\nline2", GoLoader.Unescape("line1\%0Aline2"))
		Assert.Equal("", GoLoader.Unescape(""))
	}

	Decode() {
		var packages = {
			"m/p": {
				"Root": "\%2Freal\%2Fsrc\%2F",
				"Target": "\%2Freal\%2Fout\%2F",
				"Dir": "\%2Freal\%2Fsrc\%2Fp",
				"DefaultGODEBUG": "a\%3D1",
				"Error": "",
				"GoFiles": ["p.go", "\%2Freal\%2Fout\%2Fgocache-list\%2Fab\%2Fabcd-d"],
				"SFiles": [],
				"SysoFiles": [],
				"CgoFiles": [],
				"EmbedPatterns": ["all\%3Atemplates"],
				"TestEmbedPatterns": [],
				"XTestEmbedPatterns": [],
				"EmbedFiles": ["templates\%2Fa+b.txt"],
			},
			"fmt": {
				"Root": "\%2Freal\%2Fsrc\%2F",
				"Target": "\%2Freal\%2Fout\%2F",
				"Dir": "\%2Fgoroot\%2Fsrc\%2Ffmt",
				"DefaultGODEBUG": "",
				"Error": "",
				"GoFiles": ["print.go"],
				"SFiles": [],
				"SysoFiles": [],
				"CgoFiles": [],
				"EmbedPatterns": [],
				"TestEmbedPatterns": [],
				"XTestEmbedPatterns": [],
				"EmbedFiles": [],
			},
			"m": {
				"Root": "\%2Freal\%2Fsrc\%2F",
				"Target": "\%2Freal\%2Fout\%2F",
				"Dir": "\%2Freal\%2Fsrc",
				"DefaultGODEBUG": "",
				"Error": "",
				"GoFiles": [],
				"SFiles": [],
				"SysoFiles": [],
				"CgoFiles": [],
				"EmbedPatterns": [],
				"TestEmbedPatterns": [],
				"XTestEmbedPatterns": [],
				"EmbedFiles": [],
			},
		}

		GoLoader.Decode(packages, "/(PACKAGE_m)/", "/(TARGET_m)/")

		// Paths under the package and target directories are named through the Soup macros
		Assert.Equal("/(PACKAGE_m)/p", packages["m/p"]["Dir"])
		Assert.Equal("/(PACKAGE_m)", packages["m"]["Dir"])
		Assert.Equal("/goroot/src/fmt", packages["fmt"]["Dir"])
		Assert.ListEqual(["p.go", "/(TARGET_m)/gocache-list/ab/abcd-d"], packages["m/p"]["GoFiles"])
		Assert.ListEqual(["all:templates"], packages["m/p"]["EmbedPatterns"])
		Assert.ListEqual(["templates/a b.txt"], packages["m/p"]["EmbedFiles"])
		Assert.Equal("a=1", packages["m/p"]["DefaultGODEBUG"])
		Assert.False(packages["m/p"].containsKey("Root"))
		Assert.False(packages["m/p"].containsKey("Target"))
	}
}
