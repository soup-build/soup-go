// <copyright file="recipe-build-task-unit-tests.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "soup-test" for SoupTest
import "../../extension/tasks/recipe-build-task" for RecipeBuildTask
import "../../test/assert" for Assert

class RecipeBuildTaskUnitTests {
	construct new() {
	}

	RunTests() {
		System.print("RecipeBuildTaskUnitTests.Defaults")
		this.Defaults()
		System.print("RecipeBuildTaskUnitTests.Everything")
		this.Everything()
		System.print("RecipeBuildTaskUnitTests.Unsupported")
		this.Unsupported()
		System.print("RecipeBuildTaskUnitTests.Invalid")
		this.Invalid()
	}

	Evaluate(recipe) {
		SoupTest.initialize()
		SoupTest.globalState["Recipe"] = recipe
		RecipeBuildTask.evaluate()
		return SoupTest.activeState["Build"]
	}

	Defaults() {
		var build = this.Evaluate({ "Name": "hello", "Language": "Go|0", "Version": "1.0.0" })

		Assert.ListEqual([], SoupTest.logs)
		Assert.ListEqual([], SoupTest.operations)
		Assert.MapEqual(
			{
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
			},
			build)
	}

	Everything() {
		var build = this.Evaluate({
			"Name": "app",
			"Packages": ["./cmd/...", "./internal/..."],
			"Tags": ["netgo"],
			"CompilerFlags": ["-m"],
			"LinkerFlags": ["-s", "-w"],
			"Run": "example.com/app/cmd/app",
			"Executables": { "example.com/app/cmd/app": "app" },
			"TrimPath": false,
			"Tests": {
				"Build": true,
				"Run": true,
				"SkipRun": ["example.com/app/slow/..."],
				"Arguments": ["-test.short"],
				"Timeout": "2m",
				"TempDirectory": "/tmp/",
				"Environment": { "APP_ENV": "test" },
			},
		})

		Assert.MapEqual(
			{
				"Packages": ["./cmd/...", "./internal/..."],
				"Tags": ["netgo"],
				"CompilerFlags": ["-m"],
				"LinkerFlags": ["-s", "-w"],
				"Run": "example.com/app/cmd/app",
				"Executables": { "example.com/app/cmd/app": "app" },
				"Tests": {
					"Build": true,
					"Run": true,
					"SkipRun": ["example.com/app/slow/..."],
					"Arguments": ["-test.short"],
					"Timeout": "2m",
					"TempDirectory": "/tmp/",
					"Environment": { "APP_ENV": "test" },
				},
			},
			build)
	}

	Unsupported() {
		Assert.Aborts("Cgo is not supported") { this.Evaluate({ "Cgo": true }) }
		Assert.Aborts("Race is not supported") { this.Evaluate({ "Race": true }) }
		Assert.Aborts("Coverage is not supported") { this.Evaluate({ "Coverage": true }) }
		Assert.Aborts("PGO is not supported") { this.Evaluate({ "PGO": "default.pgo" }) }
		Assert.Aborts("BuildMode only supports 'exe'") { this.Evaluate({ "BuildMode": "pie" }) }
		Assert.Aborts("TrimPath is reserved") { this.Evaluate({ "TrimPath": true }) }
		// Saying no to an unsupported feature is fine
		this.Evaluate({ "Cgo": false, "Race": false, "BuildMode": "exe", "TrimPath": false })
	}

	Invalid() {
		Assert.Aborts("Packages must be a list of strings") { this.Evaluate({ "Packages": "./..." }) }
		Assert.Aborts("Packages must not be empty") { this.Evaluate({ "Packages": [] }) }
		Assert.Aborts("invalid pattern: -modfile=x") { this.Evaluate({ "Packages": ["-modfile=x"] }) }
		Assert.Aborts("invalid tag") { this.Evaluate({ "Tags": ["a,b"] }) }
		Assert.Aborts("Tests must be a table") { this.Evaluate({ "Tests": true }) }
		Assert.Aborts("Tests.Speed is not known") { this.Evaluate({ "Tests": { "Speed": 1 } }) }
		Assert.Aborts("Tests.Build must be true or false") { this.Evaluate({ "Tests": { "Build": "yes" } }) }
		Assert.Aborts("Tests.Run needs Tests.Build") { this.Evaluate({ "Tests": { "Run": true } }) }
		Assert.Aborts("Tests.Timeout must be a duration") { this.Evaluate({ "Tests": { "Timeout": 10 } }) }
		// TempDirectory: a directory always ends in a separator, '' stays ''
		Assert.Equal("/var/tmp/", this.Evaluate({ "Tests": { "TempDirectory": "/var/tmp" } })["Tests"]["TempDirectory"])
		Assert.Equal("/var/tmp/", this.Evaluate({ "Tests": { "TempDirectory": "/var/tmp/" } })["Tests"]["TempDirectory"])
		Assert.Equal("", this.Evaluate({ "Tests": { "TempDirectory": "" } })["Tests"]["TempDirectory"])
		Assert.Aborts("Tests.TempDirectory must be an absolute directory") {
			this.Evaluate({ "Tests": { "TempDirectory": 5 } })
		}

		// Environment: what the launcher cleans cannot be redirected, the rest can be set
		for (name in ["HOME", "TMPDIR", "PWD"]) {
			Assert.Aborts("Tests.Environment may not set %(name)") {
				this.Evaluate({ "Tests": { "Environment": { name: "/x" } } })
			}
		}

		Assert.MapEqual(
			{ "PATH": "/opt/bin", "GOPROXY": "direct", "tmpdir": "x" },
			this.Evaluate({ "Tests": { "Environment": { "PATH": "/opt/bin", "GOPROXY": "direct", "tmpdir": "x" } } })["Tests"]["Environment"])
		Assert.Aborts("invalid variable name") { this.Evaluate({ "Tests": { "Environment": { "": "1" } } }) }

		Assert.Aborts("Tests.TempDirectory must be an absolute directory") {
			this.Evaluate({ "Tests": { "TempDirectory": "relative/tmp" } })
		}
		Assert.Aborts("Tests.Environment must be a table of strings") {
			this.Evaluate({ "Tests": { "Environment": { "A": 1 } } })
		}
		Assert.Aborts("invalid variable name") { this.Evaluate({ "Tests": { "Environment": { "A=B": "1" } } }) }
		for (name in ["bin/a", "", ".", "..", "-o", "--help", "/a"]) {
			Assert.Aborts("Executables holds an invalid file name") { this.Evaluate({ "Executables": { "m/a": name } }) }
		}

		this.Evaluate({ "Executables": { "m/a": "a.b-c_d", "m/b": ".hidden", "m/c": "..." } })
		Assert.Aborts("Run must be a string") { this.Evaluate({ "Run": ["a"] }) }
	}
}
