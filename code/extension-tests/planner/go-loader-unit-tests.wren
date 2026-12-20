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
		System.print("GoLoaderUnitTests.Decode_TestMain")
		this.Decode_TestMain()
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
				"GOFLAGS=-buildvcs=false",
				"GOPROXY=off",
				"GOTOOLCHAIN=local",
				"GOWORK=off",
				"CGO_ENABLED=0",
				"GOOS=linux",
				"GOARCH=amd64",
				"GOAMD64=v1",
				"SOUP_GO_FINGERPRINT=3:0000abcd",
				"/bin/sh", "-c", GoLoader.Script, "sh", "/(TARGET_x)/",
				"/go/bin/go",
				"list",
				"-e",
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
			["/go/bin/go", "list", "-e", "-deps", "-test", "-f"],
			arguments[21..26])
		Assert.ListEqual(["--", "./cmd/...", "./internal/..."], arguments[28..-1])
		// Tags reach every go command of the launcher through GOFLAGS
		Assert.Equal("GOFLAGS=-buildvcs=false -tags=integration,netgo", arguments[7])

		config["GOARCH"] = "arm64"
		arguments = GoLoader.Arguments(config, "0:0")
		Assert.ListEqual(["GOOS=linux", "GOARCH=arm64", "GOARM64=v8.0"], arguments[12..14])
		config["GOARCH"] = "riscv64"
		Assert.Aborts("Unsupported GOARCH: riscv64") { GoLoader.Arguments(config, "0:0") }
	}

	Template() {
		var template = GoLoader.Template("/(PACKAGE_x)/", "/(TARGET_x)/")
		// A synthesized test main (its source is an absolute path) is marked in the key
		Assert.True(template.startsWith("{{if .Error}}#soup-go-error\n{{.Error}}\n#soup-go-end\n{{end}}'{{.ImportPath}}"))
		Assert.True(template.contains(
			"'{{.ImportPath}}{{if eq .Name \"main\"}}{{if not .ForTest}}{{if .GoFiles}}" +
			"{{if eq (slice (index .GoFiles 0) 0 1) \"/\"}}#{{end}}{{end}}{{end}}{{end}}': { Root: "))
		Assert.True(template.contains("': { Root: '{{urlquery `/(PACKAGE_x)/`}}', Target: '{{urlquery `/(TARGET_x)/`}}', Dir: '{{urlquery .Dir}}', "))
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
		// The only line breaks are around the error of a package that could not be loaded
		Assert.False(template[template.indexOf("{{end}}'")..-1].contains("\n"))
		// With or without a module: decides the -lang of a package
		Assert.True(template.contains("Module: {{if .Module}}true{{else}}false{{end}}, MainModule:"))
		Assert.False(template.contains("CgoFiles"))
		// The launcher refuses the paths that would end a raw string of the template
		var script = GoLoader.Script
		Assert.True(script.startsWith("case \"$PWD$1\" in *\\`*) "))
		// ... keeps the answer, reports package errors and an empty answer, and only then
		// hands the answer on
		Assert.True(script.contains("\"$go\" \"$@\" > \"$out\" || exit $?; "))
		Assert.True(script.contains("if grep -q '^#soup-go-error$' \"$out\"; then "))
		Assert.True(script.contains("if [ ! -s \"$out\" ]; then "))
		Assert.True(script.contains("uses cgo, which soup-go does not support"))
		Assert.True(script.endsWith("exit 1; fi; cat \"$out\""))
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
			".hg": ["store"],
		}]))
		// A Soup target directory inside the package: found by its ".soup" directory
		Assert.Equal(base, GoLoader.Fingerprint(["go.mod", {
			"pkg": ["a.go"],
			"out": [{ "go": [{ "local": [{ "x": [{ "1.0.0": [{ "hash": [{ ".soup": ["a.bor"], "obj": ["fmt.a"], "bin": ["x"] }] }] }] }] }] }],
		}]))
		// Everything else counts: hidden files and directories, node_modules (embeds can
		// name them)
		Assert.False(base == GoLoader.Fingerprint(["go.mod", ".env", { "pkg": ["a.go"] }]))
		Assert.False(base == GoLoader.Fingerprint(["go.mod", { "pkg": ["a.go"], ".assets": ["logo.png"] }]))
		Assert.False(base == GoLoader.Fingerprint(["go.mod", { "pkg": ["a.go"], "node_modules": ["x.js"] }]))
		// A ".soup" directory in the package root is skipped, the root itself is not
		Assert.Equal(base, GoLoader.Fingerprint(["go.mod", { "pkg": ["a.go"], ".soup": ["a.bor"] }]))
		Assert.False(
			GoLoader.Fingerprint(["go.mod", { ".soup": ["a.bor"] }]) ==
			GoLoader.Fingerprint(["go.mod", "new.go", { ".soup": ["a.bor"], "pkg": ["a.go"] }]))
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
				"GoFiles": ["p.go", "\%2Freal\%2Fout\%2Fgocache-list\%2Fab\%2Fabcd-d"],
				"SFiles": [],
				"SysoFiles": [],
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
				"GoFiles": ["print.go"],
				"SFiles": [],
				"SysoFiles": [],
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
				"GoFiles": [],
				"SFiles": [],
				"SysoFiles": [],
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

	Entry(name, files) {
		return {
			"Root": "\%2Freal\%2Fsrc\%2F",
			"Target": "\%2Freal\%2Fout+dir\%2F",
			"Dir": "\%2Freal\%2Fsrc\%2Fx",
			"Name": name,
			"DefaultGODEBUG": "",
			"GoFiles": files,
			"SFiles": [],
			"SysoFiles": [],
			"EmbedPatterns": [],
			"TestEmbedPatterns": [],
			"XTestEmbedPatterns": [],
			"EmbedFiles": [],
		}
	}

	Decode_TestMain() {
		// A hand written main package in a directory named "tool.test", and the main the go
		// command synthesized for the tests of m/x: only the second is a test main
		var packages = {
			"m/tool.test": this.Entry("main", ["main.go"]),
			"m/x": this.Entry("x", ["x.go"]),
			"m/x.test#": this.Entry("main", ["\%2Freal\%2Fout+dir\%2Fgocache-list\%2Fab\%2Fabcd-d"]),
		}
		Assert.Equal("/real/out dir/", GoLoader.RealTargetDirectory(packages))
		Assert.Equal("", GoLoader.RealTargetDirectory({}))

		GoLoader.Decode(packages, "/(PACKAGE_x)/", "/(TARGET_x)/")
		Assert.Equal(3, packages.count)
		Assert.False(packages["m/tool.test"]["TestMain"])
		Assert.False(packages["m/x"]["TestMain"])
		Assert.True(packages["m/x.test"]["TestMain"])
		Assert.ListEqual(["/(TARGET_x)/gocache-list/ab/abcd-d"], packages["m/x.test"]["GoFiles"])

		// Both under one import path: an error, not one silently replacing the other
		packages = {
			"m/x.test": this.Entry("main", ["main.go"]),
			"m/x": this.Entry("x", ["x.go"]),
			"m/x.test#": this.Entry("main", ["\%2Freal\%2Fout+dir\%2Fgocache-list\%2Fab\%2Fabcd-d"]),
		}
		Assert.Aborts("The main package m/x.test has the import path the go command gives the test binary of m/x.") {
			GoLoader.Decode(packages, "/(PACKAGE_x)/", "/(TARGET_x)/")
		}
	}
}
