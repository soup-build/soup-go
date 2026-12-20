// <copyright file="go-loader.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "./go-naming" for GoNaming

/// <summary>
/// The loader: the `go list` invocation that resolves modules, build constraints, embeds and
/// test variants, and the decoding of what it prints.
/// </summary>
class GoLoader {
	/// <summary>
	/// The fields holding file names or free text. `go list` prints them through the template
	/// function urlquery so that no quote, backslash or line break can reach the SML parser.
	/// Import paths cannot contain any of those and are printed as they are.
	/// </summary>
	static EncodedLists { [
		"GoFiles",
		"SFiles",
		"SysoFiles",
		"CgoFiles",
		"EmbedPatterns",
		"TestEmbedPatterns",
		"XTestEmbedPatterns",
		"EmbedFiles",
	] }

	/// <summary>
	/// The `go list -f` template. It prints one SML table entry per package:
	///   '<key>': { Dir: '...', Name: '...', ... }
	/// Separators are only written between items because SML rejects a trailing comma.
	///
	/// Soup hands the extension its directories as macros ("/(PACKAGE_name)/") and replaces
	/// them in operation arguments just before running. The loader prints real paths, and Soup
	/// only accepts files under the package directory when they are named through the macro.
	/// So the macros are written into the template: what comes back in Root and Target is what
	/// they stand for, and Decode can translate the loader's paths back. They are written as
	/// Go raw strings, which is why the launcher refuses a path with a back quote (Guard).
	///
	/// The main package `go list -test` synthesizes for a test binary has the import path
	/// "p.test", and so has a hand written main package in a directory named "p.test". The
	/// synthesized one is recognised by its single source file, an absolute path into the Go
	/// cache, and gets "#" appended to its key (no import path contains one); Decode takes it
	/// off again and reports the clash.
	/// </summary>
	static Template(packageDirectory, targetDirectory) {
		var fields = [
			"Root: '{{urlquery `%(packageDirectory)`}}'",
			"Target: '{{urlquery `%(targetDirectory)`}}'",
			"Dir: '{{urlquery .Dir}}'",
			"Name: '{{.Name}}'",
			"Standard: {{.Standard}}",
			"MainModule: {{if .Module}}{{.Module.Main}}{{else}}false{{end}}",
			"GoVersion: '{{if .Module}}{{.Module.GoVersion}}{{end}}'",
			"ForTest: '{{.ForTest}}'",
		]
		for (name in GoLoader.EncodedLists) {
			fields.add("%(name): [%(GoLoader.ListTemplate_(".%(name)", "urlquery"))]")
		}

		fields.add("Imports: [%(GoLoader.ListTemplate_(".Imports", "print"))]")
		fields.add(
			"ImportMap: { {{$first := true}}{{range $key, $value := .ImportMap}}" +
			"{{if $first}}{{$first = false}}{{else}}, {{end}}'{{$key}}': '{{$value}}'{{end}} }")
		// Deps is long. Only packages that are linked need it. A main package recompiled for
		// a test ("p [p.test]" with the name main) is a library there and is not linked.
		fields.add(
			"Deps: [{{if and (eq .Name \"main\") (not .ForTest)}}%(GoLoader.ListTemplate_(".Deps", "print")){{end}}]")
		fields.add("DefaultGODEBUG: '{{urlquery .DefaultGODEBUG}}'")
		fields.add("Error: '{{if .Error}}{{urlquery .Error.Err}}{{end}}'")

		var generated =
			"{{if eq .Name \"main\"}}{{if not .ForTest}}{{if .GoFiles}}" +
			"{{if eq (slice (index .GoFiles 0) 0 1) \"/\"}}%(GoLoader.TestMainMark){{end}}{{end}}{{end}}{{end}}"
		return "'{{.ImportPath}}%(generated)': { " + fields.join(", ") + " }"
	}

	/// <summary>
	/// What the template appends to the key of a synthesized test main.
	/// </summary>
	static TestMainMark { "#" }

	/// <summary>
	/// A shell script in front of the go command: it stops with a message when the package
	/// directory (the working directory) or "$1", the target directory, has a back quote in
	/// its path, which would end the raw strings of the template early; otherwise it runs
	/// the rest of its arguments.
	/// </summary>
	static Guard {
		return "case \"$PWD$1\" in *\\`*) " +
			"echo \"soup-go: the package or target directory has a back quote in its path, " +
			"which the Go extension does not support: $PWD $1\" >&2; exit 1;; esac; " +
			"shift; exec \"$@\""
	}

	static ListTemplate_(field, function) {
		return "{{range $index, $item := %(field)}}{{if $index}}, {{end}}'{{%(function) $item}}'{{end}}"
	}

	/// <summary>
	/// The environment every Go command runs with, as arguments for /usr/bin/env.
	/// Nothing is read from the user's Go configuration and nothing is fetched.
	///   cache  the GOCACHE directory
	///
	/// HOME is removed, see WithoutHome. -buildvcs=false stops the go command from looking for
	/// version control directories above the package, which Soup would record as files that
	/// are missing and therefore always out of date.
	///
	/// There is no -mod flag: the go command then does what `go build` does, it refuses to
	/// change go.mod (-mod=readonly), or uses the vendor directory when the module has one
	/// (-mod=vendor).
	/// </summary>
	static Environment(config, cache) {
		return GoLoader.WithoutHome + [
			"GOENV=off",
			"GOCACHE=%(cache)",
			"GOMODCACHE=%(config["ModCache"])",
			"GOFLAGS=-buildvcs=false",
			"GOPROXY=off",
			"GOTOOLCHAIN=local",
			"GOWORK=off",
			"CGO_ENABLED=0",
		]
	}

	/// <summary>
	/// The /usr/bin/env arguments that start a Go tool without HOME.
	/// Every Go tool opens its telemetry counters below the user configuration directory,
	/// $HOME/.config. Soup runs operations with HOME=/, the directory cannot be created, and
	/// Soup then finds a file the operation asked for missing on every later build and runs the
	/// operation again. Without HOME (and XDG_CONFIG_HOME) the tools skip telemetry altogether.
	/// </summary>
	static WithoutHome { ["-u", "HOME", "-u", "XDG_CONFIG_HOME"] }

	/// <summary>
	/// The arguments of the loader operation, to be run by /usr/bin/env in the package directory.
	///   config       GoExecutable ModCache GOOS GOARCH Tags Packages TestsBuild TargetDirectory
	///                PackageDirectory
	///   fingerprint  see Fingerprint
	/// </summary>
	static Arguments(config, fingerprint) {
		var arguments = GoLoader.Environment(config, config["TargetDirectory"] + "gocache-list")
		arguments.add("GOOS=%(config["GOOS"])")
		arguments.add("GOARCH=%(config["GOARCH"])")
		arguments.addAll(GoLoader.Architecture(config["GOARCH"]))
		arguments.add("SOUP_GO_FINGERPRINT=%(fingerprint)")
		arguments.addAll(["/bin/sh", "-c", GoLoader.Guard, "sh", config["TargetDirectory"]])
		arguments.add(config["GoExecutable"])
		arguments.add("list")
		// -e: packages that cannot be loaded are listed with their error instead of stopping
		// at the first one. The planner reports them all.
		arguments.add("-e")
		arguments.add("-deps")
		if (config["TestsBuild"]) arguments.add("-test")
		if (config["Tags"].count > 0) {
			arguments.add("-tags")
			arguments.add(config["Tags"].join(","))
		}

		arguments.add("-f")
		arguments.add(GoLoader.Template(config["PackageDirectory"], config["TargetDirectory"]))
		arguments.add("--")
		for (pattern in config["Packages"]) arguments.add(pattern)

		return arguments
	}

	/// <summary>
	/// The environment variable that pins the instruction set level of the target to the
	/// toolchain default, whatever the machine running the build is: GOAMD64=v1, GOARM64=v8.0.
	/// </summary>
	static Architecture(architecture) {
		if (architecture == "amd64") return ["GOAMD64=v1"]
		if (architecture == "arm64") return ["GOARM64=v8.0"]
		Fiber.abort("Unsupported GOARCH: %(architecture)")
	}

	/// <summary>
	/// "<count>:<checksum>" over every file path below the package directory, as found in the
	/// Soup global state "FileSystem" (a list of file names whose last item may be a table of
	/// sub directories). Soup reruns an operation when its command or a file it read changes.
	/// The go command reads the directories it lists, so Soup does see a file appear in one of
	/// those; it does not see a new directory nobody listed yet, nor is it told why a listing
	/// changed. Making the set of paths part of the loader command covers every case the same
	/// way: any file added, removed or renamed anywhere runs the loader again.
	///
	/// Everything the go command could read is included: hidden directories and files (an
	/// embed pattern can name them), node_modules, testdata. Left out is only what it never
	/// reads: version control directories (embedding refuses them), and Soup's own - ".soup"
	/// and any target directory, recognised by its ".soup" child, in case the output root lies
	/// inside the package directory. The package directory itself is never taken for one.
	/// </summary>
	static Fingerprint(fileSystem) {
		var state = [0, 2166136261]
		GoLoader.FingerprintDirectory_(fileSystem, "", state, true)
		return "%(state[0]):%(GoNaming.Hex(state[1]))"
	}

	static SkippedDirectories_ { [".git", ".hg", ".svn", ".bzr", ".soup"] }

	static FingerprintDirectory_(entries, prefix, state, isRoot) {
		var names = []
		var children = null
		for (entry in entries) {
			if (entry is String) {
				names.add(entry)
			} else if (entry is Map) {
				children = entry
			}
		}

		if (!isRoot && children != null && children.containsKey(".soup")) return

		if (names.count > 0) {
			// One checksum pass per directory rather than per file
			state[0] = state[0] + names.count
			state[1] = GoNaming.Checksum(state[1], prefix + "\n" + GoNaming.Sort(names).join("\n") + "\n")
		}

		if (children != null) {
			for (child in GoNaming.Sort(children.keys.toList)) {
				if (GoLoader.SkippedDirectories_.contains(child)) continue
				GoLoader.FingerprintDirectory_(children[child], prefix + child + "/", state, false)
			}
		}
	}

	/// <summary>
	/// The real target directory, as the loader printed it, or "" for an empty table. Call
	/// before Decode.
	/// </summary>
	static RealTargetDirectory(packages) {
		for (entry in packages) return GoLoader.Unescape(entry.value["Target"])
		return ""
	}

	/// <summary>
	/// Decode the package table printed by the loader, in place, and return it.
	/// Paths under the package and target directories are rewritten to start with the macro
	/// (packageDirectory, targetDirectory) Soup knows them by. Every entry gets "TestMain":
	/// whether it is the main package the go command synthesized for a test binary.
	/// </summary>
	static Decode(packages, packageDirectory, targetDirectory) {
		var lists = GoLoader.EncodedLists
		var root = null
		var target = null
		var marked = []
		for (entry in packages) {
			var package = entry.value
			if (root == null) {
				root = GoLoader.Unescape(package["Root"])
				target = GoLoader.Unescape(package["Target"])
			}

			package.remove("Root")
			package.remove("Target")
			package["TestMain"] = entry.key.endsWith(GoLoader.TestMainMark)
			if (package["TestMain"]) marked.add(entry.key)

			var directory = GoLoader.Unescape(package["Dir"])
			if ((directory + "/").startsWith(root)) {
				directory = packageDirectory + (directory + "/")[root.bytes.count..-1]
				directory = directory[0..-2]
			}

			package["Dir"] = directory
			package["DefaultGODEBUG"] = GoLoader.Unescape(package["DefaultGODEBUG"])
			package["Error"] = GoLoader.Unescape(package["Error"])
			for (name in lists) {
				var list = package[name]
				for (i in 0...list.count) {
					var value = list[i]
					if (value.contains("\%") || value.contains("+")) {
						value = GoLoader.Unescape(value)
						if (value.startsWith(target)) {
							// A file the loader generated in its cache
							value = targetDirectory + value[target.bytes.count..-1]
						} else if (value.startsWith(root)) {
							value = packageDirectory + value[root.bytes.count..-1]
						}

						list[i] = value
					}
				}
			}
		}

		for (key in marked) {
			var importPath = key[0...(key.bytes.count - GoLoader.TestMainMark.bytes.count)]
			if (packages.containsKey(importPath)) {
				Fiber.abort(
					"The main package %(importPath) has the import path the go command gives the test " +
					"binary of %(importPath[0..-6]). Rename its directory, or leave one of the two out of Packages.")
			}

			packages[importPath] = packages.remove(key)
		}

		return packages
	}

	/// <summary>
	/// Reverse the Go template function urlquery (url.QueryEscape).
	/// </summary>
	static Unescape(value) {
		if (!value.contains("\%")) {
			return value.contains("+") ? value.replace("+", " ") : value
		}

		// The separator is by far the most common escape. Let the native code handle it.
		value = value.replace("\%2F", "/")
		if (!value.contains("\%")) {
			return value.contains("+") ? value.replace("+", " ") : value
		}

		var parts = value.split("\%")
		var result = parts[0].replace("+", " ")
		for (i in 1...parts.count) {
			var part = parts[i]
			if (part.bytes.count < 2) Fiber.abort("Malformed escape in loader output: %(value)")
			var byte = GoLoader.HexDigit_(part.bytes[0]) * 16 + GoLoader.HexDigit_(part.bytes[1])
			result = result + String.fromByte(byte) + part[2..-1].replace("+", " ")
		}

		return result
	}

	static HexDigit_(byte) {
		if (byte >= 0x30 && byte <= 0x39) return byte - 0x30
		if (byte >= 0x41 && byte <= 0x46) return byte - 0x41 + 10
		if (byte >= 0x61 && byte <= 0x66) return byte - 0x61 + 10
		Fiber.abort("Malformed escape in loader output")
	}
}
