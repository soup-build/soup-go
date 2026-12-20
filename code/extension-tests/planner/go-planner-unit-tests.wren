// <copyright file="go-planner-unit-tests.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "../../extension/planner/go-naming" for GoNaming
import "../../extension/planner/go-operation" for GoOperation
import "../../extension/planner/go-planner" for GoPlanner
import "../../test/assert" for Assert

class GoPlannerUnitTests {
	construct new() {
	}

	RunTests() {
		System.print("GoPlannerUnitTests.LanguageVersion")
		this.LanguageVersion()
		System.print("GoPlannerUnitTests.Plain_Library")
		this.Plain_Library()
		System.print("GoPlannerUnitTests.Debug_OnlyMainModule")
		this.Debug_OnlyMainModule()
		System.print("GoPlannerUnitTests.Standard_Library")
		this.Standard_Library()
		System.print("GoPlannerUnitTests.Assembly")
		this.Assembly()
		System.print("GoPlannerUnitTests.Syso")
		this.Syso()
		System.print("GoPlannerUnitTests.Embed")
		this.Embed()
		System.print("GoPlannerUnitTests.Main_Link")
		this.Main_Link()
		System.print("GoPlannerUnitTests.Test_Variants")
		this.Test_Variants()
		System.print("GoPlannerUnitTests.Test_MainPackageVariantIsLibrary")
		this.Test_MainPackageVariantIsLibrary()
		System.print("GoPlannerUnitTests.Test_Run")
		this.Test_Run()
		System.print("GoPlannerUnitTests.Test_SkipRun")
		this.Test_SkipRun()
		System.print("GoPlannerUnitTests.ExecutableNames")
		this.ExecutableNames()
		System.print("GoPlannerUnitTests.ExternalArchives")
		this.ExternalArchives()
		System.print("GoPlannerUnitTests.Directories")
		this.Directories()
		System.print("GoPlannerUnitTests.HandWrittenTestSuffix")
		this.HandWrittenTestSuffix()
		System.print("GoPlannerUnitTests.CrossArchitecture")
		this.CrossArchitecture()
		System.print("GoPlannerUnitTests.ScratchNames")
		this.ScratchNames()
		System.print("GoPlannerUnitTests.Test_Script")
		this.Test_Script()
		System.print("GoPlannerUnitTests.Language")
		this.Language()
		System.print("GoPlannerUnitTests.ShortNames_Collision")
		this.ShortNames_Collision()
		System.print("GoPlannerUnitTests.Deterministic")
		this.Deterministic()
		System.print("GoPlannerUnitTests.Launcher")
		this.Launcher()
	}

	Config() {
		return {
			"TargetDirectory": "/out/",
			"PackageDirectory": "/src/",
			"GoRoot": "/go/",
			"ToolDirectory": "/go/pkg/tool/linux_amd64/",
			"GoVersion": "1.27.5",
			"ModCache": "/mod/",
			"GOOS": "linux",
			"GOARCH": "amd64",
			"Flavor": "Release",
			"CompilerFlags": [],
			"LinkerFlags": [],
			"ExecutableNames": {},
			"TestsRun": false,
			"TestsSkipRun": [],
			"TestsArguments": [],
			"TestsTimeout": "10m",
			"TestsTempDirectory": "/tmp/",
			"RealTargetDirectory": "/real/out/",
			"TestsEnvironment": {},
			"ExternalArchives": {},
		}
	}

	Package(directory, name, overrides) {
		var package = {
			"Dir": directory,
			"Name": name,
			"Standard": false,
			"MainModule": true,
			"GoVersion": "1.25",
			"ForTest": "",
			"TestMain": false,
			"Module": true,
			"GoFiles": ["%(name).go"],
			"SFiles": [],
			"SysoFiles": [],
			"EmbedPatterns": [],
			"TestEmbedPatterns": [],
			"XTestEmbedPatterns": [],
			"EmbedFiles": [],
			"Imports": [],
			"ImportMap": {},
			"Deps": [],
			"DefaultGODEBUG": "",
		}
		for (entry in overrides) package[entry.key] = entry.value
		return package
	}

	Standard(name, overrides) {
		var package = this.Package("/go/src/%(name)", name.split("/")[-1], {
			"Standard": true,
			"Module": false,
			"MainModule": false,
			"GoVersion": "",
		})
		for (entry in overrides) package[entry.key] = entry.value
		return package
	}

	/// Find an operation by title.
	/// Go tools are started through "/usr/bin/env -u HOME -u XDG_CONFIG_HOME". To keep the
	/// expectations readable the launcher is checked here and removed: the operation returned
	/// has the tool as its executable (or env, when variables are set) and the remaining
	/// arguments.
	Find(plan, title) {
		for (operation in plan["Operations"]) {
			if (operation.Title == title) {
				var arguments = operation.Arguments
				if (operation.Executable != "/usr/bin/env" || arguments[0] != "-u") return operation
				// ... and every one of them is told the target platform
				Assert.ListEqual(
					["-u", "HOME", "-u", "XDG_CONFIG_HOME", "GOOS=linux", "GOARCH=amd64", "GOAMD64=v1"],
					arguments[0..6])
				var executable = "/usr/bin/env"
				var rest = arguments[7..-1]
				if (rest[0].startsWith("/")) {
					executable = rest[0]
					rest = rest[1..-1]
				}

				return GoOperation.new(
					operation.Title,
					executable,
					rest,
					operation.WorkingDirectory,
					operation.DeclaredInput,
					operation.DeclaredOutput)
			}
		}

		Fiber.abort("No operation titled: %(title)")
	}

	Has(plan, title) {
		for (operation in plan["Operations"]) {
			if (operation.Title == title) return true
		}

		return false
	}

	LanguageVersion() {
		Assert.Equal("1.25", GoPlanner.LanguageVersion("1.25"))
		Assert.Equal("1.25", GoPlanner.LanguageVersion("1.25.7"))
		Assert.Equal("1.27", GoPlanner.LanguageVersion("1.27rc1"))
		// A module without a go directive
		Assert.Equal("1.16", GoPlanner.LanguageVersion(""))
	}

	Plain_Library() {
		var packages = {
			"m/lib": this.Package("/src/lib", "lib", { "GoFiles": ["a.go", "b.go"], "Imports": ["fmt", "unsafe"] }),
			"fmt": this.Standard("fmt", {}),
		}
		var plan = GoPlanner.new(this.Config()).Plan(packages)

		var write = this.Find(plan, "WriteFile [/out/obj/m,lib.importcfg]")
		Assert.Equal("./writefile.exe", write.Executable)
		Assert.ListEqual(
			["/out/obj/m,lib.importcfg", "# import config\npackagefile fmt=/out/obj/fmt.a\n"],
			write.Arguments)
		Assert.ListEqual(["/out/obj/m,lib.importcfg"], write.DeclaredOutput)

		var compile = this.Find(plan, "Compile m/lib")
		Assert.Equal("/go/pkg/tool/linux_amd64/compile", compile.Executable)
		Assert.Equal("/src/lib/", compile.WorkingDirectory)
		Assert.ListEqual(
			[
				"-o", "/out/obj/m,lib.a",
				"-trimpath", "/out/obj/=>",
				"-p", "m/lib",
				"-lang=go1.25",
				"-complete",
				"-goversion", "go1.27.5",
				"-c=4",
				"-nolocalimports",
				"-importcfg", "/out/obj/m,lib.importcfg",
				"-pack",
				"./a.go", "./b.go",
			],
			compile.Arguments)
		Assert.ListEqual(
			["/src/lib/a.go", "/src/lib/b.go", "/out/obj/m,lib.importcfg", "/out/obj/fmt.a"],
			compile.DeclaredInput)
		Assert.ListEqual(["/out/obj/m,lib.a"], compile.DeclaredOutput)

		Assert.MapEqual({}, plan["Executables"])
		Assert.MapEqual({}, plan["TestExecutables"])
		Assert.MapEqual({ "fmt": "/out/obj/fmt.a" }, plan["StandardArchives"])
	}

	Debug_OnlyMainModule() {
		var config = this.Config()
		config["Flavor"] = "Debug"
		config["CompilerFlags"] = ["-m"]
		var packages = {
			"m/lib": this.Package("/src/lib", "lib", { "Imports": ["dep/x"] }),
			"dep/x": this.Package("/mod/dep@v1.0.0/x", "x", { "MainModule": false, "GoVersion": "" }),
			"fmt": this.Standard("fmt", {}),
		}
		var plan = GoPlanner.new(config).Plan(packages)

		var mine = this.Find(plan, "Compile m/lib").Arguments
		Assert.ListEqual(["-c=4", "-N", "-l", "-m", "-nolocalimports"], mine[10..14])

		// Third party and standard library packages are compiled as `go build` would
		var theirs = this.Find(plan, "Compile dep/x").Arguments
		Assert.False(theirs.contains("-N"))
		Assert.False(theirs.contains("-m"))
		Assert.True(theirs.contains("-lang=go1.16"))
		var standard = this.Find(plan, "Compile fmt").Arguments
		Assert.False(standard.contains("-N"))
		Assert.False(standard.contains("-m"))
	}

	Standard_Library() {
		var packages = {
			"fmt": this.Standard("fmt", { "GoFiles": ["print.go"], "Imports": ["os"] }),
			// One of the packages cmd/go compiles without -complete
			"os": this.Standard("os", { "GoFiles": ["file.go"] }),
			"net": this.Standard("net", {
				"GoFiles": ["net.go"],
				"Imports": ["vendor/golang.org/x/net/dns/dnsmessage"],
				"ImportMap": { "golang.org/x/net/dns/dnsmessage": "vendor/golang.org/x/net/dns/dnsmessage" },
			}),
			"vendor/golang.org/x/net/dns/dnsmessage": this.Standard("vendor/golang.org/x/net/dns/dnsmessage", {
				"GoFiles": ["message.go"],
			}),
			"unsafe": this.Standard("unsafe", { "GoFiles": ["unsafe.go"] }),
		}
		var plan = GoPlanner.new(this.Config()).Plan(packages)

		Assert.ListEqual(
			[
				"-o", "/out/obj/fmt.a",
				"-trimpath", "/out/obj/=>",
				"-p", "fmt",
				"-lang=go1.27",
				"-std",
				"-complete",
				"-goversion", "go1.27.5",
				"-c=4",
				"-nolocalimports",
				"-importcfg", "/out/obj/fmt.importcfg",
				"-pack",
				"./print.go",
			],
			this.Find(plan, "Compile fmt").Arguments)
		Assert.Equal("/go/src/fmt/", this.Find(plan, "Compile fmt").WorkingDirectory)

		var os = this.Find(plan, "Compile os").Arguments
		Assert.True(os.contains("-std"))
		Assert.False(os.contains("-complete"))

		Assert.ListEqual(
			[
				"/out/obj/net.importcfg",
				"# import config\n" +
				"importmap golang.org/x/net/dns/dnsmessage=vendor/golang.org/x/net/dns/dnsmessage\n" +
				"packagefile vendor/golang.org/x/net/dns/dnsmessage=/out/obj/vendor,golang.org,x,net,dns,dnsmessage.a\n",
			],
			this.Find(plan, "WriteFile [/out/obj/net.importcfg]").Arguments)
		Assert.ListEqual(
			["/go/src/net/net.go", "/out/obj/net.importcfg", "/out/obj/vendor,golang.org,x,net,dns,dnsmessage.a"],
			this.Find(plan, "Compile net").DeclaredInput)

		// unsafe has no archive
		Assert.False(this.Has(plan, "Compile unsafe"))
		Assert.MapEqual(
			{
				"fmt": "/out/obj/fmt.a",
				"os": "/out/obj/os.a",
				"net": "/out/obj/net.a",
				"vendor/golang.org/x/net/dns/dnsmessage": "/out/obj/vendor,golang.org,x,net,dns,dnsmessage.a",
			},
			plan["StandardArchives"])
	}

	Assembly() {
		var packages = {
			"m/fastsum": this.Package("/src/fastsum", "fastsum", {
				"GoFiles": ["sum_amd64.go"],
				"SFiles": ["sum_amd64.s", "other.s"],
			}),
			"internal/cpu": this.Standard("internal/cpu", { "GoFiles": ["cpu.go"], "SFiles": ["cpu.s"] }),
		}
		var plan = GoPlanner.new(this.Config()).Plan(packages)

		// The empty header the symabis pass includes instead of the real one
		var header = this.Find(plan, "WriteFile [/out/obj/symabis-include/go_asm.h]")
		Assert.ListEqual(["/out/obj/symabis-include/go_asm.h", ""], header.Arguments)

		var symabis = this.Find(plan, "Symabis m/fastsum")
		Assert.Equal("/go/pkg/tool/linux_amd64/asm", symabis.Executable)
		Assert.Equal("/src/fastsum/", symabis.WorkingDirectory)
		Assert.ListEqual(
			[
				"-p", "m/fastsum",
				"-trimpath", "/out/obj/=>",
				"-I", "/out/obj/symabis-include/",
				"-I", "/go/pkg/include",
				"-D", "GOOS_linux",
				"-D", "GOARCH_amd64",
				"-D", "GOAMD64_v1",
				"-gensymabis",
				"-o", "/out/obj/m,fastsum.symabis",
				"./sum_amd64.s", "./other.s",
			],
			symabis.Arguments)
		Assert.ListEqual(
			["/out/obj/symabis-include/go_asm.h", "/src/fastsum/sum_amd64.s", "/src/fastsum/other.s"],
			symabis.DeclaredInput)
		Assert.ListEqual(["/out/obj/m,fastsum.symabis"], symabis.DeclaredOutput)

		var compile = this.Find(plan, "Compile m/fastsum")
		Assert.ListEqual(
			[
				"-o", "/out/obj/m,fastsum.asm/compile.a",
				"-trimpath", "/out/obj/=>",
				"-p", "m/fastsum",
				"-lang=go1.25",
				"-goversion", "go1.27.5",
				"-symabis", "/out/obj/m,fastsum.symabis",
				"-c=4",
				"-nolocalimports",
				"-importcfg", "/out/obj/m,fastsum.importcfg",
				"-pack",
				"-asmhdr", "/out/obj/m,fastsum.asm/go_asm.h",
				"./sum_amd64.go",
			],
			compile.Arguments)
		Assert.ListEqual(
			["/src/fastsum/sum_amd64.go", "/out/obj/m,fastsum.importcfg", "/out/obj/m,fastsum.symabis"],
			compile.DeclaredInput)
		Assert.ListEqual(
			["/out/obj/m,fastsum.asm/compile.a", "/out/obj/m,fastsum.asm/go_asm.h"],
			compile.DeclaredOutput)

		var assemble = this.Find(plan, "Assemble m/fastsum sum_amd64.s")
		Assert.ListEqual(
			[
				"-p", "m/fastsum",
				"-trimpath", "/out/obj/=>",
				"-I", "/out/obj/m,fastsum.asm/",
				"-I", "/go/pkg/include",
				"-D", "GOOS_linux",
				"-D", "GOARCH_amd64",
				"-D", "GOAMD64_v1",
				"-o", "/out/obj/m,fastsum.asm/sum_amd64.o",
				"./sum_amd64.s",
			],
			assemble.Arguments)
		Assert.ListEqual(
			["/src/fastsum/sum_amd64.s", "/out/obj/m,fastsum.asm/go_asm.h"],
			assemble.DeclaredInput)
		Assert.ListEqual(["/out/obj/m,fastsum.asm/sum_amd64.o"], assemble.DeclaredOutput)

		// The final archive is the output of the pack operation only
		var pack = this.Find(plan, "Pack m/fastsum")
		Assert.Equal("/bin/sh", pack.Executable)
		Assert.ListEqual(
			[
				"-c", GoPlanner.PackScript, "sh",
				"/out/obj/m,fastsum.a",
				"/out/obj/m,fastsum.asm/compile.a",
				"/out/obj/m,fastsum.asm/sum_amd64.o",
				"/out/obj/m,fastsum.asm/other.o",
			],
			pack.Arguments)
		Assert.ListEqual(
			[
				"/out/obj/m,fastsum.asm/compile.a",
				"/out/obj/m,fastsum.asm/sum_amd64.o",
				"/out/obj/m,fastsum.asm/other.o",
			],
			pack.DeclaredInput)
		Assert.ListEqual(["/out/obj/m,fastsum.a"], pack.DeclaredOutput)
		Assert.Equal(
			"set -e; out=$1; shift; cat \"$1\" > \"$out\"; shift; for f in \"$@\"; do n=${f##*/}; s=$(wc -c < \"$f\"); " +
			"case $n in *.syso) [ ${#n} -le 16 ] || n=$(printf '\%.11s' \"$n\").syso;; esac; " +
			"printf '\%-16.16s\%-12d\%-6d\%-6d\%-8o\%-10d`\\n' \"$n\" 0 0 0 420 \"$s\" >> \"$out\"; " +
			"cat \"$f\" >> \"$out\"; [ $(($(wc -c < \"$out\") \% 2)) -eq 0 ] || printf '\\000' >> \"$out\"; done",
			GoPlanner.PackScript)

		// Standard library assembly gets -std
		var standard = this.Find(plan, "Assemble internal/cpu cpu.s").Arguments
		Assert.ListEqual(["-D", "GOARCH_amd64", "-std", "-D", "GOAMD64_v1"], standard[10..14])
		Assert.Equal("internal/cpu", standard[1])
	}

	Syso() {
		var packages = {
			"m/blob": this.Package("/src/blob", "blob", { "SysoFiles": ["blob_linux_amd64.syso"] }),
		}
		var plan = GoPlanner.new(this.Config()).Plan(packages)

		var compile = this.Find(plan, "Compile m/blob")
		Assert.Equal("/out/obj/m,blob.compile.a", compile.Arguments[1])
		Assert.False(compile.Arguments.contains("-complete"))
		Assert.False(compile.Arguments.contains("-symabis"))
		Assert.ListEqual(
			["sh", "/out/obj/m,blob.a", "/out/obj/m,blob.compile.a", "/src/blob/blob_linux_amd64.syso"],
			this.Find(plan, "Pack m/blob").Arguments[2..-1])
		Assert.False(this.Has(plan, "Symabis m/blob"))
	}

	Embed() {
		var packages = {
			"m/greet": this.Package("/src/greet", "greet", {
				"EmbedPatterns": ["greeting.txt", "templates"],
				"EmbedFiles": ["greeting.txt", "templates/a.txt"],
			}),
		}
		var plan = GoPlanner.new(this.Config()).Plan(packages)

		var write = this.Find(plan, "WriteFile [/out/obj/m,greet.embedcfg]")
		Assert.Equal(
			"{\n" +
			"\t\"Patterns\": {\n" +
			"\t\t\"greeting.txt\": [\"greeting.txt\"],\n" +
			"\t\t\"templates\": [\"templates/a.txt\"]\n" +
			"\t},\n" +
			"\t\"Files\": {\n" +
			"\t\t\"greeting.txt\": \"/src/greet/greeting.txt\",\n" +
			"\t\t\"templates/a.txt\": \"/src/greet/templates/a.txt\"\n" +
			"\t}\n" +
			"}\n",
			write.Arguments[1])

		var compile = this.Find(plan, "Compile m/greet")
		Assert.ListEqual(
			["-importcfg", "/out/obj/m,greet.importcfg", "-embedcfg", "/out/obj/m,greet.embedcfg", "-pack", "./greet.go"],
			compile.Arguments[12..-1])
		Assert.ListEqual(
			[
				"/src/greet/greet.go",
				"/out/obj/m,greet.importcfg",
				"/out/obj/m,greet.embedcfg",
				"/src/greet/greeting.txt",
				"/src/greet/templates/a.txt",
			],
			compile.DeclaredInput)
	}

	Main_Link() {
		var config = this.Config()
		config["LinkerFlags"] = ["-s", "-w"]
		var packages = {
			"m/cmd/a": this.Package("/src/cmd/a", "main", {
				"Imports": ["fmt"],
				"Deps": ["fmt", "runtime", "unsafe"],
				"DefaultGODEBUG": "a=1,b=0",
			}),
			"fmt": this.Standard("fmt", {}),
			"runtime": this.Standard("runtime", {}),
		}
		var plan = GoPlanner.new(config).Plan(packages)

		// A main package is compiled as "main" and also sees the runtime package
		var compile = this.Find(plan, "Compile m/cmd/a")
		Assert.ListEqual(["-o", "/out/obj/m,cmd,a.a", "-trimpath", "/out/obj/=>", "-p", "main"], compile.Arguments[0..5])
		Assert.ListEqual(
			["/src/cmd/a/main.go", "/out/obj/m,cmd,a.importcfg", "/out/obj/fmt.a", "/out/obj/runtime.a"],
			compile.DeclaredInput)
		Assert.Equal(
			"# import config\npackagefile fmt=/out/obj/fmt.a\npackagefile runtime=/out/obj/runtime.a\n",
			this.Find(plan, "WriteFile [/out/obj/m,cmd,a.importcfg]").Arguments[1])

		Assert.Equal(
			"packagefile m/cmd/a=/out/obj/m,cmd,a.a\n" +
			"packagefile fmt=/out/obj/fmt.a\n" +
			"packagefile runtime=/out/obj/runtime.a\n",
			this.Find(plan, "WriteFile [/out/obj/m,cmd,a.link.importcfg]").Arguments[1])

		var link = this.Find(plan, "Link m/cmd/a")
		Assert.Equal("/usr/bin/env", link.Executable)
		Assert.ListEqual(
			[
				"GOROOT=/go",
				"/go/pkg/tool/linux_amd64/link",
				"-o", "/out/bin/a",
				"-importcfg", "/out/obj/m,cmd,a.link.importcfg",
				"-X=runtime.godebugDefault=a=1,b=0",
				"-buildmode=exe",
				"-s", "-w",
				"/out/obj/m,cmd,a.a",
			],
			link.Arguments)
		Assert.ListEqual(
			["/out/obj/m,cmd,a.link.importcfg", "/out/obj/m,cmd,a.a", "/out/obj/fmt.a", "/out/obj/runtime.a"],
			link.DeclaredInput)
		Assert.ListEqual(["/out/bin/a"], link.DeclaredOutput)

		Assert.MapEqual({ "m/cmd/a": "/out/bin/a" }, plan["Executables"])
		// A main package is not a shared archive
		Assert.MapEqual({ "fmt": "/out/obj/fmt.a", "runtime": "/out/obj/runtime.a" }, plan["StandardArchives"])
	}

	TestPackages() {
		return {
			"m/greet": this.Package("/src/greet", "greet", { "Imports": ["m/textutil"] }),
			"m/textutil": this.Package("/src/textutil", "textutil", {}),
			"m/textutil [m/textutil.test]": this.Package("/src/textutil", "textutil", {
				"ForTest": "m/textutil",
				"GoFiles": ["textutil.go", "textutil_test.go"],
				"Imports": ["testing"],
			}),
			"m/greet [m/textutil.test]": this.Package("/src/greet", "greet", {
				"ForTest": "m/textutil",
				"Imports": ["m/textutil [m/textutil.test]"],
				"ImportMap": { "m/textutil": "m/textutil [m/textutil.test]" },
			}),
			"m/textutil_test [m/textutil.test]": this.Package("/src/textutil", "textutil_test", {
				"ForTest": "m/textutil",
				"GoFiles": ["x_test.go"],
				"Imports": ["m/greet [m/textutil.test]", "m/textutil [m/textutil.test]", "testing"],
				"ImportMap": {
					"m/greet": "m/greet [m/textutil.test]",
					"m/textutil": "m/textutil [m/textutil.test]",
				},
			}),
			"m/textutil.test": this.Package("/src/textutil", "main", {
				"TestMain": true,
				"GoFiles": ["/out/gocache-list/8f/8f85-d"],
				"Imports": ["m/textutil [m/textutil.test]", "m/textutil_test [m/textutil.test]", "testing"],
				"ImportMap": {
					"m/textutil": "m/textutil [m/textutil.test]",
					"m/textutil_test": "m/textutil_test [m/textutil.test]",
				},
				"Deps": [
					"m/greet [m/textutil.test]",
					"m/textutil [m/textutil.test]",
					"m/textutil_test [m/textutil.test]",
					"runtime",
					"testing",
				],
				"DefaultGODEBUG": "a=1",
			}),
			"testing": this.Standard("testing", {}),
			"runtime": this.Standard("runtime", {}),
		}
	}

	Test_Variants() {
		var plan = GoPlanner.new(this.Config()).Plan(this.TestPackages())

		// The package under test, with its test files
		var underTest = this.Find(plan, "Compile m/textutil [m/textutil.test]")
		Assert.ListEqual(
			["-o", "/out/obj/m,textutil@m,textutil.test.a", "-trimpath", "/out/obj/=>", "-p", "m/textutil"],
			underTest.Arguments[0..5])
		Assert.ListEqual(["./textutil.go", "./textutil_test.go"], underTest.Arguments[-2..-1])

		// A dependent package recompiled against it
		var recompiled = this.Find(plan, "Compile m/greet [m/textutil.test]")
		Assert.Equal("m/greet", recompiled.Arguments[5])
		Assert.Equal(
			"# import config\npackagefile m/textutil=/out/obj/m,textutil@m,textutil.test.a\n",
			this.Find(plan, "WriteFile [/out/obj/m,greet@m,textutil.test.importcfg]").Arguments[1])
		Assert.ListEqual(
			["/src/greet/greet.go", "/out/obj/m,greet@m,textutil.test.importcfg", "/out/obj/m,textutil@m,textutil.test.a"],
			recompiled.DeclaredInput)

		// The plain packages are still built for everyone else
		Assert.Equal("/out/obj/m,greet.a", this.Find(plan, "Compile m/greet").Arguments[1])
		Assert.ListEqual(
			["/src/greet/greet.go", "/out/obj/m,greet.importcfg", "/out/obj/m,textutil.a"],
			this.Find(plan, "Compile m/greet").DeclaredInput)

		// The external test package
		var external = this.Find(plan, "Compile m/textutil_test [m/textutil.test]")
		Assert.Equal("m/textutil_test", external.Arguments[5])
		Assert.Equal("/out/obj/m,textutil_test@m,textutil.test.a", external.Arguments[1])

		// The generated test main is copied out of the Go cache, only when it differs
		var copy = this.Find(plan, "Copy test main m/textutil.test")
		Assert.Equal("/bin/sh", copy.Executable)
		Assert.ListEqual(
			[
				"-c", "cmp -s \"$1\" \"$2\" || cp \"$1\" \"$2\"", "sh",
				"/out/gocache-list/8f/8f85-d",
				"/out/testmain/m,textutil.test.go",
			],
			copy.Arguments)
		Assert.ListEqual(["/out/gocache-list/8f/8f85-d"], copy.DeclaredInput)
		Assert.ListEqual(["/out/testmain/m,textutil.test.go"], copy.DeclaredOutput)

		var main = this.Find(plan, "Compile m/textutil.test")
		Assert.ListEqual(
			[
				"-o", "/out/obj/m,textutil.test.a",
				"-trimpath", "/out/testmain/m,textutil.test.go=>_testmain.go;/out/obj/=>",
				"-p", "main",
				"-lang=go1.25",
				"-complete",
				"-goversion", "go1.27.5",
				"-c=4",
				"-nolocalimports",
				"-importcfg", "/out/obj/m,textutil.test.importcfg",
				"-pack",
				"/out/testmain/m,textutil.test.go",
			],
			main.Arguments)
		Assert.Equal("/out/testmain/m,textutil.test.go", main.DeclaredInput[0])

		Assert.Equal(
			"packagefile m/textutil.test=/out/obj/m,textutil.test.a\n" +
			"packagefile m/greet=/out/obj/m,greet@m,textutil.test.a\n" +
			"packagefile m/textutil=/out/obj/m,textutil@m,textutil.test.a\n" +
			"packagefile m/textutil_test=/out/obj/m,textutil_test@m,textutil.test.a\n" +
			"packagefile runtime=/out/obj/runtime.a\n" +
			"packagefile testing=/out/obj/testing.a\n",
			this.Find(plan, "WriteFile [/out/obj/m,textutil.test.link.importcfg]").Arguments[1])

		var link = this.Find(plan, "Link m/textutil.test")
		Assert.ListEqual(
			[
				"GOROOT=/go",
				"/go/pkg/tool/linux_amd64/link",
				"-o", "/out/test/m,textutil.test",
				"-importcfg", "/out/obj/m,textutil.test.link.importcfg",
				"-X=runtime.godebugDefault=a=1",
				"-buildmode=exe",
				"-X", "testing.testBinary=1",
				"/out/obj/m,textutil.test.a",
			],
			link.Arguments)
		Assert.ListEqual(
			[
				"/out/obj/m,textutil.test.link.importcfg",
				"/out/obj/m,textutil.test.a",
				"/out/obj/m,greet@m,textutil.test.a",
				"/out/obj/m,textutil@m,textutil.test.a",
				"/out/obj/m,textutil_test@m,textutil.test.a",
				"/out/obj/runtime.a",
				"/out/obj/testing.a",
			],
			link.DeclaredInput)

		Assert.MapEqual({ "m/textutil": "/out/test/m,textutil.test" }, plan["TestExecutables"])
		Assert.MapEqual({}, plan["Executables"])
		// Tests.Run is off
		Assert.False(this.Has(plan, "Test m/textutil"))
	}

	Test_MainPackageVariantIsLibrary() {
		// The tests of a main package: its test variant has the name main but is a library
		var packages = {
			"m/app": this.Package("/src/app", "main", { "Deps": ["runtime"] }),
			"m/app [m/app.test]": this.Package("/src/app", "main", {
				"ForTest": "m/app",
				"GoFiles": ["main.go", "main_test.go"],
				"Imports": ["testing"],
			}),
			"m/app.test": this.Package("/src/app", "main", {
				"TestMain": true,
				"GoFiles": ["/out/gocache-list/aa/aa-d"],
				"Imports": ["m/app [m/app.test]", "testing"],
				"ImportMap": { "m/app": "m/app [m/app.test]" },
				"Deps": ["m/app [m/app.test]", "runtime", "testing"],
			}),
			"testing": this.Standard("testing", {}),
			"runtime": this.Standard("runtime", {}),
		}
		var plan = GoPlanner.new(this.Config()).Plan(packages)

		var variant = this.Find(plan, "Compile m/app [m/app.test]")
		Assert.Equal("m/app", variant.Arguments[5])
		Assert.False(variant.DeclaredInput.contains("/out/obj/runtime.a"))
		Assert.False(this.Has(plan, "Link m/app [m/app.test]"))
		Assert.Equal("main", this.Find(plan, "Compile m/app").Arguments[5])
		Assert.Equal("main", this.Find(plan, "Compile m/app.test").Arguments[5])
		Assert.MapEqual({ "m/app": "/out/bin/app" }, plan["Executables"])
		Assert.MapEqual({ "m/app": "/out/test/m,app.test" }, plan["TestExecutables"])
	}

	Test_Run() {
		var config = this.Config()
		config["TestsRun"] = true
		config["TestsArguments"] = ["-test.short"]
		config["TestsTimeout"] = "2m"
		config["TestsEnvironment"] = { "ZED": "last", "ALPHA": "first" }
		var plan = GoPlanner.new(config).Plan(this.TestPackages())

		var run = this.Find(plan, "Test m/textutil")
		Assert.Equal("/usr/bin/env", run.Executable)
		// As `go test`: in the package directory
		Assert.Equal("/src/textutil/", run.WorkingDirectory)
		Assert.ListEqual(
			[
				"PWD=/src/textutil",
				"PATH=/go/bin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
				// Short and without commas: see PlanTestRun_
				// A directory of the test's own below the shared one, made by the launcher
				"TMPDIR=/tmp/sg48884aa6",
				"HOME=/out/t/99d05877/",
				"GOMODCACHE=/mod",
				"GOPROXY=off",
				"ALPHA=first",
				"ZED=last",
				// The launcher is told its two directories; it does not read the environment
				"/bin/sh", "-c", GoPlanner.TestScript, "sh", "/out/t/99d05877/", "/tmp/sg48884aa6",
				"/out/test/m,textutil.test",
				"-test.paniconexit0",
				"-test.timeout=2m",
				"-test.short",
			],
			run.Arguments)
		Assert.ListEqual(["/out/test/m,textutil.test"], run.DeclaredInput)
		Assert.ListEqual([], run.DeclaredOutput)

		var directories = plan["Operations"][0]
		Assert.True(directories.Arguments.contains("/out/t/99d05877/"))

		// A temporary directory of the test's own
		config["TestsTempDirectory"] = ""
		plan = GoPlanner.new(config).Plan(this.TestPackages())
		run = this.Find(plan, "Test m/textutil")
		Assert.Equal("TMPDIR=/out/t/99d05877/", run.Arguments[2])
		Assert.Equal("HOME=/out/t/99d05877/", run.Arguments[3])
		// The launcher empties HOME and has no second directory to make
		var shell = run.Arguments.indexOf("/bin/sh")
		Assert.ListEqual(
			["/bin/sh", "-c", GoPlanner.TestScript, "sh", "/out/t/99d05877/", "", "/out/test/m,textutil.test"],
			run.Arguments[shell..(shell + 6)])

		// The variables the launcher's directories come from cannot be set by the recipe ...
		for (name in ["HOME", "TMPDIR", "PWD"]) {
			config["TestsEnvironment"] = { name: "/somewhere/else" }
			Assert.Aborts("Tests.Environment may not set %(name)") { GoPlanner.new(config).Plan(this.TestPackages()) }
		}

		// ... the others can: the later assignment wins in env
		config["TestsEnvironment"] = { "PATH": "/opt/bin:/usr/bin", "GOPROXY": "direct", "GOMODCACHE": "/other" }
		run = this.Find(GoPlanner.new(config).Plan(this.TestPackages()), "Test m/textutil")
		var arguments = run.Arguments
		Assert.True(arguments.indexOf("PATH=/opt/bin:/usr/bin") > arguments.indexOf("PATH=/go/bin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"))
		Assert.True(arguments.indexOf("GOPROXY=direct") > arguments.indexOf("GOPROXY=off"))
		Assert.True(arguments.indexOf("GOMODCACHE=/other") > arguments.indexOf("GOMODCACHE=/mod"))
		Assert.True(arguments.indexOf("GOMODCACHE=/other") < arguments.indexOf("/bin/sh"))
	}

	Test_Script() {
		var script = GoPlanner.TestScript
		// Directories come from the arguments and are checked for their shape
		Assert.True(script.startsWith("home=$1 tmp=$2; shift 2; "))
		Assert.False(script.contains("$TMPDIR"))
		Assert.False(script.contains("$HOME"))
		Assert.True(script.contains("case \"$home\" in /*/t/*/) hex \"${h##*/t/}\" || refuse \"$home\";; *) refuse \"$home\";; esac; "))
		Assert.True(script.contains("case \"$tmp\" in /*/sg*) hex \"${tmp##*/sg}\" || refuse \"$tmp\";; *) refuse \"$tmp\";; esac; "))
		// Read-only leftovers are removed, the directory is made private and not reused
		Assert.True(script.contains("chmod -R u+w \"$tmp\" 2>/dev/null; rm -rf \"$tmp\" || return 1; "))
		Assert.True(script.contains("mkdir -m 700 \"$tmp\" || exit 125; "))
		Assert.False(script.contains("mkdir -p"))
		// The test is a child: clean up after it and pass its status on
		Assert.True(script.endsWith("\"$@\"; status=$?; clean; exit $status"))
		Assert.False(script.contains("exec "))
	}

	Language() {
		// The go directive of the module; 1.16 for a module without one; the toolchain's
		// version for the standard library and for a package outside any module
		var packages = {
			"m/a": this.Package("/src/a", "a", { "GoVersion": "1.21.3" }),
			"old/b": this.Package("/mod/old/b", "b", { "MainModule": false, "GoVersion": "" }),
			"loose/c": this.Package("/src/vendor/loose/c", "c", { "MainModule": false, "Module": false, "GoVersion": "" }),
			"runtime": this.Standard("runtime", {}),
		}
		var plan = GoPlanner.new(this.Config()).Plan(packages)
		Assert.True(this.Find(plan, "Compile m/a").Arguments.contains("-lang=go1.21"))
		Assert.True(this.Find(plan, "Compile old/b").Arguments.contains("-lang=go1.16"))
		Assert.True(this.Find(plan, "Compile loose/c").Arguments.contains("-lang=go1.27"))
		Assert.True(this.Find(plan, "Compile runtime").Arguments.contains("-lang=go1.27"))
		Assert.Equal("1.27", GoPlanner.LanguageVersion("1.27rc1"))
		Assert.Equal("1.9", GoPlanner.LanguageVersion("1.9"))
	}

	ShortNames_Collision() {
		// Two names with the same eight digits both get sixteen, the others keep eight
		var weak = Fn.new {|value| value.contains("twin") ? "0000aaaa" : GoNaming.Hex(GoNaming.Checksum(value)) }
		var names = GoPlanner.ShortNames(["m/twin1.test", "m/other.test", "m/twin2.test"], "/real/out/", weak)
		Assert.Equal(GoNaming.LongHex("/real/out/m,twin1.test"), names["m/twin1.test"])
		Assert.Equal(GoNaming.LongHex("/real/out/m,twin2.test"), names["m/twin2.test"])
		Assert.False(names["m/twin1.test"] == names["m/twin2.test"])
		Assert.Equal(16, names["m/twin1.test"].bytes.count)
		Assert.Equal(8, names["m/other.test"].bytes.count)
		// The same in any order
		var reversed = GoPlanner.ShortNames(["m/twin2.test", "m/twin1.test"], "/real/out/", weak)
		Assert.Equal(names["m/twin1.test"], reversed["m/twin1.test"])
	}

	Test_SkipRun() {
		var config = this.Config()
		config["TestsRun"] = true

		config["TestsSkipRun"] = ["m/textutil"]
		Assert.False(this.Has(GoPlanner.new(config).Plan(this.TestPackages()), "Test m/textutil"))

		config["TestsSkipRun"] = ["m/..."]
		Assert.False(this.Has(GoPlanner.new(config).Plan(this.TestPackages()), "Test m/textutil"))

		config["TestsSkipRun"] = ["m/textutil/..."]
		Assert.False(this.Has(GoPlanner.new(config).Plan(this.TestPackages()), "Test m/textutil"))

		// A prefix of the name is not a prefix of the path
		config["TestsSkipRun"] = ["m/text/...", "m/textuti", "m/greet"]
		var plan = GoPlanner.new(config).Plan(this.TestPackages())
		Assert.True(this.Has(plan, "Test m/textutil"))
		// Skipped tests are still built
		config["TestsSkipRun"] = ["m/textutil"]
		Assert.True(this.Has(GoPlanner.new(config).Plan(this.TestPackages()), "Link m/textutil.test"))
	}

	ExecutableNames() {
		var packages = {
			"m/client/cmd/app": this.Package("/src/client/cmd/app", "main", {}),
			"m/server/cmd/app": this.Package("/src/server/cmd/app", "main", {}),
			"m/cmd/tool": this.Package("/src/cmd/tool", "main", {}),
			"runtime": this.Standard("runtime", {}),
		}

		// A unique last element is the name; colliding ones fall back to the flat import path
		var plan = GoPlanner.new(this.Config()).Plan(packages)
		Assert.MapEqual(
			{
				"m/client/cmd/app": "/out/bin/m,client,cmd,app",
				"m/server/cmd/app": "/out/bin/m,server,cmd,app",
				"m/cmd/tool": "/out/bin/tool",
			},
			plan["Executables"])

		// The recipe can name them
		var config = this.Config()
		config["ExecutableNames"] = { "m/client/cmd/app": "client", "m/server/cmd/app": "server" }
		plan = GoPlanner.new(config).Plan(packages)
		Assert.MapEqual(
			{
				"m/client/cmd/app": "/out/bin/client",
				"m/server/cmd/app": "/out/bin/server",
				"m/cmd/tool": "/out/bin/tool",
			},
			plan["Executables"])
		Assert.Equal("/out/bin/client", this.Find(plan, "Link m/client/cmd/app").Arguments[3])

		// Two packages may not end up with the same name
		config["ExecutableNames"] = { "m/client/cmd/app": "tool" }
		Assert.Aborts("would both be written to bin/tool") {
			GoPlanner.new(config).Plan(packages)
		}

		config["ExecutableNames"] = { "m/missing": "x" }
		Assert.Aborts("m/missing, which is not a main package") {
			GoPlanner.new(config).Plan(packages)
		}
	}

	ExternalArchives() {
		var config = this.Config()
		config["ExternalArchives"] = {
			"fmt": "/std/obj/fmt.a",
			"runtime": "/std/obj/runtime.a",
		}
		var packages = {
			"m/cmd/a": this.Package("/src/cmd/a", "main", { "Imports": ["fmt"], "Deps": ["fmt", "runtime"] }),
			"fmt": this.Standard("fmt", {}),
			"runtime": this.Standard("runtime", {}),
		}
		var plan = GoPlanner.new(config).Plan(packages)

		// Nothing of the standard library is compiled here
		Assert.False(this.Has(plan, "Compile fmt"))
		Assert.False(this.Has(plan, "Compile runtime"))
		Assert.MapEqual({}, plan["StandardArchives"])

		Assert.Equal(
			"# import config\npackagefile fmt=/std/obj/fmt.a\npackagefile runtime=/std/obj/runtime.a\n",
			this.Find(plan, "WriteFile [/out/obj/m,cmd,a.importcfg]").Arguments[1])
		Assert.ListEqual(
			["/src/cmd/a/main.go", "/out/obj/m,cmd,a.importcfg", "/std/obj/fmt.a", "/std/obj/runtime.a"],
			this.Find(plan, "Compile m/cmd/a").DeclaredInput)
		Assert.ListEqual(
			["/out/obj/m,cmd,a.link.importcfg", "/out/obj/m,cmd,a.a", "/std/obj/fmt.a", "/std/obj/runtime.a"],
			this.Find(plan, "Link m/cmd/a").DeclaredInput)
	}

	Directories() {
		var config = this.Config()
		config["TestsRun"] = true
		var packages = this.TestPackages()
		packages["m/fastsum"] = this.Package("/src/fastsum", "fastsum", { "SFiles": ["sum.s"] })
		packages["m/cmd/a"] = this.Package("/src/cmd/a", "main", {})
		var plan = GoPlanner.new(config).Plan(packages)

		var directories = plan["Operations"][0]
		Assert.Equal("MakeDir [8 directories]", directories.Title)
		Assert.Equal("/usr/bin/env", directories.Executable)
		Assert.ListEqual(
			[
				"mkdir", "-p",
				"/out/bin/",
				"/out/obj/",
				"/out/obj/m,fastsum.asm/",
				"/out/obj/symabis-include/",
				"/out/t/",
				"/out/t/99d05877/",
				"/out/test/",
				"/out/testmain/",
			],
			directories.Arguments)
		// Only the directories directly below the target are declared
		Assert.ListEqual(
			["/out/bin/", "/out/obj/", "/out/t/", "/out/test/", "/out/testmain/"],
			directories.DeclaredOutput)
	}

	HandWrittenTestSuffix() {
		// A program whose import path ends in ".test" is a program, not a test binary
		var config = this.Config()
		config["TestsRun"] = true
		var packages = this.TestPackages()
		packages["m/tool.test"] = this.Package("/src/tool.test", "main", { "Deps": ["runtime"] })
		var plan = GoPlanner.new(config).Plan(packages)

		Assert.Equal("/out/bin/tool.test", plan["Executables"]["m/tool.test"])
		Assert.False(plan["TestExecutables"].containsKey("m/tool"))
		Assert.False(this.Has(plan, "Test m/tool"))
		var link = this.Find(plan, "Link m/tool.test")
		Assert.False(link.Arguments.contains("testing.testBinary=1"))
		// The real test binary is still one
		Assert.Equal("/out/test/m,textutil.test", plan["TestExecutables"]["m/textutil"])
		Assert.True(this.Has(plan, "Test m/textutil"))
	}

	CrossArchitecture() {
		var config = this.Config()
		config["GOARCH"] = "arm64"
		var packages = {
			"m/fastsum": this.Package("/src/fastsum", "fastsum", { "SFiles": ["sum_arm64.s"] }),
			"m/cmd/a": this.Package("/src/cmd/a", "main", { "Imports": ["m/fastsum"], "Deps": ["m/fastsum", "runtime"] }),
			"runtime": this.Standard("runtime", {}),
		}
		var plan = GoPlanner.new(config).Plan(packages)
		var count = 0
		for (operation in plan["Operations"]) {
			if (operation.Executable != "/usr/bin/env" || operation.Arguments[0] != "-u") continue
			if (operation.Arguments.contains("mkdir")) continue
			count = count + 1
			Assert.ListEqual(
				["-u", "HOME", "-u", "XDG_CONFIG_HOME", "GOOS=linux", "GOARCH=arm64", "GOARM64=v8.0"],
				operation.Arguments[0..6])
			Assert.False(operation.Arguments.contains("GOAMD64_v1"))
			if (operation.Title.startsWith("Assemble ")) {
				Assert.True(operation.Arguments.contains("GOARCH_arm64"))
			}
		}

		// compile x3, symabis, assemble, link
		Assert.Equal(6, count)
	}

	ScratchNames() {
		// The name of a scratch directory follows from the import path alone: the same
		// with other packages around it, in any order
		var config = this.Config()
		config["TestsRun"] = true
		var alone = this.Find(GoPlanner.new(config).Plan(this.TestPackages()), "Test m/textutil")
		var packages = this.TestPackages()
		packages["a/first"] = this.Package("/src/first", "first", {})
		packages["z/last"] = this.Package("/src/last", "last", {})
		var crowded = this.Find(GoPlanner.new(config).Plan(packages), "Test m/textutil")
		Assert.ListEqual(alone.Arguments, crowded.Arguments)

		// Another target directory (flavor, architecture, checkout, user): another
		// temporary directory, the same scratch name below the target
		var names = GoPlanner.ShortNames(["m/a.test", "m/b.test"], "/real/out/")
		var other = GoPlanner.ShortNames(["m/b.test", "m/a.test"], "/real/out-release/")
		Assert.False(names["m/a.test"] == other["m/a.test"])
		Assert.False(names["m/a.test"] == names["m/b.test"])
		Assert.Equal(8, names["m/a.test"].bytes.count)
		Assert.Equal(names["m/a.test"], GoPlanner.ShortNames(["m/a.test"], "/real/out/")["m/a.test"])
	}

	Deterministic() {
		// The same packages inserted in another order give the same operations in the same order
		var config = this.Config()
		config["TestsRun"] = true
		var first = this.TestPackages()
		var second = {}
		var keys = first.keys.toList
		for (i in (keys.count - 1)..0) second[keys[i]] = first[keys[i]]

		var a = GoPlanner.new(config).Plan(first)["Operations"]
		var b = GoPlanner.new(config).Plan(second)["Operations"]
		Assert.Equal(a.count, b.count)
		for (i in 0...a.count) {
			Assert.Equal(a[i].toString, b[i].toString)
		}

		// No two operations share a command or an output: Soup rejects both
		var commands = {}
		var outputs = {}
		for (operation in a) {
			var command = operation.WorkingDirectory + " " + operation.CommandLine
			Assert.False(commands.containsKey(command))
			commands[command] = true
			for (output in operation.DeclaredOutput) {
				Assert.False(outputs.containsKey(output))
				outputs[output] = true
			}
		}
	}

	Launcher() {
		var packages = {
			"m/cmd/a": this.Package("/src/cmd/a", "main", { "Deps": ["runtime"] }),
			"runtime": this.Standard("runtime", { "SFiles": ["asm.s"] }),
		}
		var plan = GoPlanner.new(this.Config()).Plan(packages)

		// Every Go tool runs without HOME, or its telemetry probe makes Soup rerun it forever
		var count = 0
		for (operation in plan["Operations"]) {
			var title = operation.Title
			if (title.startsWith("Compile ") || title.startsWith("Symabis ") ||
				title.startsWith("Assemble ") || title.startsWith("Link ")) {
				Assert.Equal("/usr/bin/env", operation.Executable)
				Assert.ListEqual(["-u", "HOME", "-u", "XDG_CONFIG_HOME"], operation.Arguments[0..3])
				count = count + 1
			}
		}

		Assert.Equal(5, count)

		// What remains is the command as cmd/go prints it
		Assert.Equal(
			"/go/pkg/tool/linux_amd64/compile -o /out/obj/m,cmd,a.a -trimpath /out/obj/=> -p main -lang=go1.25 " +
			"-complete -goversion go1.27.5 -c=4 -nolocalimports -importcfg /out/obj/m,cmd,a.importcfg -pack ./main.go",
			GoPlanner.ToolCommandLine(this.RawFind(plan, "Compile m/cmd/a")))
		Assert.Equal(
			"/go/pkg/tool/linux_amd64/link -o /out/bin/a -importcfg /out/obj/m,cmd,a.link.importcfg -buildmode=exe /out/obj/m,cmd,a.a",
			GoPlanner.ToolCommandLine(this.RawFind(plan, "Link m/cmd/a")))
	}

	RawFind(plan, title) {
		for (operation in plan["Operations"]) {
			if (operation.Title == title) return operation
		}

		Fiber.abort("No operation titled: %(title)")
	}
}
