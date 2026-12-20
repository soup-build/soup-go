// <copyright file="build-task-unit-tests.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "soup-test" for SoupTest
import "../../extension/tasks/build-task" for BuildTask
import "../../extension/planner/go-loader" for GoLoader
import "../../test/assert" for Assert

class BuildTaskUnitTests {
	construct new() {
	}

	RunTests() {
		System.print("BuildTaskUnitTests.Phase1_Loader")
		this.Phase1_Loader()
		System.print("BuildTaskUnitTests.Phase1_FingerprintFollowsFiles")
		this.Phase1_FingerprintFollowsFiles()
		System.print("BuildTaskUnitTests.Phase2_Build")
		this.Phase2_Build()
		System.print("BuildTaskUnitTests.Phase2_Run")
		this.Phase2_Run()
		System.print("BuildTaskUnitTests.Phase2_SharedStandardLibrary")
		this.Phase2_SharedStandardLibrary()
		System.print("BuildTaskUnitTests.Phase2_ConfigurationMismatch")
		this.Phase2_ConfigurationMismatch()
	}

	Setup() {
		SoupTest.initialize()
		var globalState = SoupTest.globalState
		globalState["Context"] = {
			"PackageDirectory": "/(PACKAGE_hello)/",
			"TargetDirectory": "/(TARGET_hello)/",
			"HostPlatform": "Linux",
		}
		globalState["Dependencies"] = {}
		globalState["FileSystem"] = ["go.mod", "main.go", "recipe.sml"]

		var activeState = SoupTest.activeState
		activeState["Go"] = {
			"Version": "1.27.5",
			"GoRoot": "/go/",
			"GoExecutable": "/go/bin/go",
			"ToolDirectory": "/go/pkg/tool/linux_amd64/",
			"ModCache": "/mod/",
		}
		activeState["Build"] = {
			"GOOS": "linux",
			"GOARCH": "amd64",
			"Flavor": "Release",
			"Packages": ["./..."],
			"Tags": [],
			"CompilerFlags": [],
			"LinkerFlags": [],
			"Executables": {},
			"Tests": {
				"Build": false,
				"Run": false,
				"SkipRun": [],
				"Arguments": [],
				"Timeout": "10m",
				"TempDirectory": "/tmp/",
				"Environment": {},
			},
		}
	}

	/// What the loader prints for a one file program, already parsed from SML
	LoaderResult() {
		var common = {
			"Root": "\%2Freal\%2Fhello\%2F",
			"Target": "\%2Freal\%2Fout\%2F",
			"SFiles": [],
			"SysoFiles": [],
			"CgoFiles": [],
			"EmbedPatterns": [],
			"TestEmbedPatterns": [],
			"XTestEmbedPatterns": [],
			"EmbedFiles": [],
			"ImportMap": {},
			"ForTest": "",
			"Error": "",
		}
		var runtime = {
			"Dir": "\%2Fgo\%2Fsrc\%2Fruntime",
			"Name": "runtime",
			"Standard": true,
			"MainModule": false,
			"GoVersion": "",
			"GoFiles": ["proc.go"],
			"Imports": [],
			"Deps": [],
			"DefaultGODEBUG": "",
		}
		var main = {
			"Dir": "\%2Freal\%2Fhello",
			"Name": "main",
			"Standard": false,
			"MainModule": true,
			"GoVersion": "1.25",
			"GoFiles": ["main.go"],
			"Imports": ["runtime"],
			"Deps": ["runtime"],
			"DefaultGODEBUG": "x\%3D1",
		}
		for (entry in common) {
			runtime[entry.key] = entry.value
			main[entry.key] = entry.value
		}

		return { "runtime": runtime, "example.com/hello": main }
	}

	SetupPhase2() {
		this.Setup()
		SoupTest.globalState["Preprocessors"] = [
			{ "Title": "Load Go packages", "Result": this.LoaderResult() },
		]
	}

	Phase1_Loader() {
		this.Setup()

		BuildTask.evaluate()

		// Only the loader: nothing can be planned before it has run
		Assert.ListEqual([], SoupTest.operations)
		Assert.Equal(1, SoupTest.preprocessorOperations.count)
		var loader = SoupTest.preprocessorOperations[0]
		Assert.Equal("Load Go packages", loader.title)
		Assert.Equal("/usr/bin/env", loader.executable)
		Assert.Equal("/(PACKAGE_hello)/", loader.workingDirectory)
		Assert.ListEqual(
			[
				"-u", "HOME", "-u", "XDG_CONFIG_HOME",
				"GOENV=off",
				"GOCACHE=/(TARGET_hello)/gocache-list",
				"GOMODCACHE=/mod/",
				"GOFLAGS=-mod=readonly -buildvcs=false",
				"GOPROXY=off",
				"GOTOOLCHAIN=local",
				"GOWORK=off",
				"CGO_ENABLED=0",
				"GOOS=linux",
				"GOARCH=amd64",
				"SOUP_GO_FINGERPRINT=" + GoLoader.Fingerprint(["go.mod", "main.go", "recipe.sml"]),
				"/go/bin/go",
				"list",
				"-deps",
				"-f",
				GoLoader.Template("/(PACKAGE_hello)/", "/(TARGET_hello)/"),
				"--",
				"./...",
			],
			loader.arguments)
		Assert.MapEqual({}, SoupTest.sharedState)
	}

	Phase1_FingerprintFollowsFiles() {
		this.Setup()
		BuildTask.evaluate()
		var before = SoupTest.preprocessorOperations[0].arguments

		this.Setup()
		SoupTest.globalState["FileSystem"] = ["go.mod", "main.go", "extra.go", "recipe.sml"]
		BuildTask.evaluate()
		var after = SoupTest.preprocessorOperations[0].arguments

		// A new file changes the loader command, and with it only the fingerprint
		Assert.False(before[14] == after[14])
		before[14] = ""
		after[14] = ""
		Assert.ListEqual(before, after)
	}

	Phase2_Build() {
		this.SetupPhase2()

		BuildTask.evaluate()

		Assert.ListEqual([], SoupTest.preprocessorOperations)
		var titles = []
		for (operation in SoupTest.operations) titles.add(operation.title)
		Assert.ListEqual(
			[
				"MakeDir [2 directories]",
				"WriteFile [/(TARGET_hello)/obj/example.com,hello.importcfg]",
				"Compile example.com/hello",
				"WriteFile [/(TARGET_hello)/obj/example.com,hello.link.importcfg]",
				"Link example.com/hello",
				"WriteFile [/(TARGET_hello)/obj/runtime.importcfg]",
				"Compile runtime",
			],
			titles)

		// Sources of the package are named through the Soup macro, not the real path
		var compile = SoupTest.operations[2]
		Assert.Equal("/(PACKAGE_hello)/", compile.workingDirectory)
		Assert.ListEqual(
			[
				"/(PACKAGE_hello)/main.go",
				"/(TARGET_hello)/obj/example.com,hello.importcfg",
				"/(TARGET_hello)/obj/runtime.a",
			],
			compile.declaredInput)

		Assert.ListEqual(["INFO: Go packages: 2, operations: 7"], SoupTest.logs)

		Assert.MapEqual(
			{
				"Language": "Go",
				"Build": {
					"Config": "linux/amd64/go1.27.5//go//",
					"Executables": { "example.com/hello": "/(TARGET_hello)/bin/hello" },
					"TestExecutables": {},
					"StandardArchives": { "runtime": "/(TARGET_hello)/obj/runtime.a" },
					"RunExecutable": "/(TARGET_hello)/bin/hello",
					"RunArguments": [],
				},
			},
			SoupTest.sharedState)
	}

	Phase2_Run() {
		this.SetupPhase2()
		SoupTest.activeState["Build"]["Run"] = "example.com/other"
		Assert.Aborts("Run names example.com/other, which is not a main package") { BuildTask.evaluate() }

		this.SetupPhase2()
		SoupTest.activeState["Build"]["Run"] = "example.com/hello"
		BuildTask.evaluate()
		Assert.Equal("/(TARGET_hello)/bin/hello", SoupTest.sharedState["Build"]["RunExecutable"])
	}

	Phase2_SharedStandardLibrary() {
		this.SetupPhase2()
		SoupTest.activeState["Build"]["Tags"] = ["b", "a"]
		SoupTest.globalState["Dependencies"] = {
			"Runtime": {
				"go-std": {
					"Context": {},
					"SharedState": {
						"Build": {
							"Config": "linux/amd64/go1.27.5//go//a,b",
							"StandardArchives": { "runtime": "/(TARGET_go-std)/obj/runtime.a" },
						},
					},
				},
				// A dependency that is not a Go standard library recipe is ignored
				"other": { "Context": {}, "SharedState": { "Build": {} } },
			},
		}

		BuildTask.evaluate()

		var titles = []
		for (operation in SoupTest.operations) titles.add(operation.title)
		Assert.False(titles.contains("Compile runtime"))
		Assert.True(titles.contains("Compile example.com/hello"))
		Assert.ListEqual(
			[
				"/(PACKAGE_hello)/main.go",
				"/(TARGET_hello)/obj/example.com,hello.importcfg",
				"/(TARGET_go-std)/obj/runtime.a",
			],
			SoupTest.operations[2].declaredInput)
		Assert.MapEqual({}, SoupTest.sharedState["Build"]["StandardArchives"])
	}

	Phase2_ConfigurationMismatch() {
		this.SetupPhase2()
		SoupTest.globalState["Dependencies"] = {
			"Runtime": {
				"go-std": {
					"SharedState": {
						"Build": {
							"Config": "linux/arm64/go1.27.5//go//",
							"StandardArchives": { "runtime": "/(TARGET_go-std)/obj/runtime.a" },
						},
					},
				},
			},
		}

		Assert.Aborts("Standard library archives cannot be shared") { BuildTask.evaluate() }
	}
}
