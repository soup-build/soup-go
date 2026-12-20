// <copyright file="recipe-build-task.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "soup" for Soup, SoupTask
import "soup|build-utils:./map-extensions" for MapExtensions
import "../planner/go-planner" for GoPlanner

/// <summary>
/// The recipe build task: reads the recipe into the build state, with defaults and validation.
/// </summary>
class RecipeBuildTask is SoupTask {
	/// <summary>
	/// Get the run before list
	/// </summary>
	static runBefore { [
		"BuildTask",
	] }

	/// <summary>
	/// Get the run after list
	/// </summary>
	static runAfter { [
		"ResolveToolsTask",
	] }

	/// <summary>
	/// The Core Execute task
	/// </summary>
	static evaluate() {
		var globalState = Soup.globalState
		var activeState = Soup.activeState

		var recipe = globalState["Recipe"]
		var build = MapExtensions.EnsureTable(activeState, "Build")

		// Features this version cannot build. Asking for one is an error, never ignored.
		for (name in ["Cgo", "Race", "Coverage"]) {
			if (recipe.containsKey(name) && recipe[name] != false) {
				Fiber.abort("Recipe property %(name) is not supported by the Go extension.")
			}
		}

		if (recipe.containsKey("TrimPath") && recipe["TrimPath"] != false) {
			Fiber.abort("Recipe property TrimPath is reserved and not implemented yet; only false is accepted.")
		}

		if (recipe.containsKey("PGO")) {
			Fiber.abort("Recipe property PGO is not supported by the Go extension.")
		}

		if (recipe.containsKey("BuildMode") && recipe["BuildMode"] != "exe") {
			Fiber.abort("Recipe property BuildMode only supports 'exe'.")
		}

		build["Packages"] = RecipeBuildTask.StringList(recipe, "Packages", ["./..."])
		if (build["Packages"].count == 0) {
			Fiber.abort("Recipe property Packages must not be empty.")
		}

		for (pattern in build["Packages"]) {
			if (pattern.startsWith("-")) {
				Fiber.abort("Recipe property Packages holds an invalid pattern: %(pattern)")
			}
		}

		build["Tags"] = RecipeBuildTask.StringList(recipe, "Tags", [])
		for (tag in build["Tags"]) {
			if (tag == "" || tag.contains(",") || tag.contains(" ")) {
				Fiber.abort("Recipe property Tags holds an invalid tag: '%(tag)'")
			}
		}

		build["CompilerFlags"] = RecipeBuildTask.StringList(recipe, "CompilerFlags", [])
		build["LinkerFlags"] = RecipeBuildTask.StringList(recipe, "LinkerFlags", [])

		if (recipe.containsKey("Run")) {
			if (!(recipe["Run"] is String)) Fiber.abort("Recipe property Run must be a string.")
			build["Run"] = recipe["Run"]
		}

		build["Executables"] = RecipeBuildTask.StringTable(recipe, "Executables", "Executables")
		for (entry in build["Executables"]) {
			var name = entry.value
			if (name == "" || name == "." || name == ".." || name.contains("/") || name.startsWith("-")) {
				Fiber.abort("Recipe property Executables holds an invalid file name for %(entry.key): '%(entry.value)'")
			}
		}

		var tests = {}
		if (recipe.containsKey("Tests")) {
			tests = recipe["Tests"]
			if (!(tests is Map)) Fiber.abort("Recipe property Tests must be a table.")
			for (name in tests.keys) {
				if (!["Build", "Run", "SkipRun", "Arguments", "Timeout", "Environment", "TempDirectory"].contains(name)) {
					Fiber.abort("Recipe property Tests.%(name) is not known.")
				}
			}
		}

		var testsBuild = RecipeBuildTask.Boolean(tests, "Build", "Tests.Build", false)
		var testsRun = RecipeBuildTask.Boolean(tests, "Run", "Tests.Run", false)
		if (testsRun && !testsBuild) {
			Fiber.abort("Recipe property Tests.Run needs Tests.Build to be true.")
		}

		var timeout = "10m"
		if (tests.containsKey("Timeout")) {
			timeout = tests["Timeout"]
			if (!(timeout is String) || timeout == "") {
				Fiber.abort("Recipe property Tests.Timeout must be a duration string such as '10m'.")
			}
		}

		// Where tests put temporary files. Empty: a directory of their own below the target
		var tempDirectory = "/tmp/"
		if (tests.containsKey("TempDirectory")) {
			tempDirectory = tests["TempDirectory"]
			if (!(tempDirectory is String) || (tempDirectory != "" && !tempDirectory.startsWith("/"))) {
				Fiber.abort(
					"Recipe property Tests.TempDirectory must be an absolute directory, " +
					"or '' for a directory per test below the target directory.")
			}

			if (tempDirectory != "" && !tempDirectory.endsWith("/")) tempDirectory = tempDirectory + "/"
		}

		build["Tests"] = {
			"Build": testsBuild,
			"Run": testsRun,
			"SkipRun": RecipeBuildTask.StringList(tests, "SkipRun", [], "Tests.SkipRun"),
			"Arguments": RecipeBuildTask.StringList(tests, "Arguments", [], "Tests.Arguments"),
			"Timeout": timeout,
			"TempDirectory": tempDirectory,
			"Environment": RecipeBuildTask.StringTable(tests, "Environment", "Tests.Environment"),
		}

		for (name in build["Tests"]["Environment"].keys) {
			if (name == "" || name.contains("=")) {
				Fiber.abort("Recipe property Tests.Environment holds an invalid variable name: '%(name)'")
			}

			if (GoPlanner.ReservedTestEnvironment.contains(name)) {
				Fiber.abort(
					"Recipe property Tests.Environment may not set %(name): the build sets it for every test run.")
			}
		}
	}

	static StringList(table, name, defaultValue) {
		return RecipeBuildTask.StringList(table, name, defaultValue, name)
	}

	static StringList(table, name, defaultValue, displayName) {
		if (!table.containsKey(name)) return defaultValue
		var value = table[name]
		if (!(value is List)) Fiber.abort("Recipe property %(displayName) must be a list of strings.")
		var result = []
		for (item in value) {
			if (!(item is String)) Fiber.abort("Recipe property %(displayName) must be a list of strings.")
			result.add(item)
		}

		return result
	}

	static StringTable(table, name, displayName) {
		var result = {}
		if (!table.containsKey(name)) return result
		var value = table[name]
		if (!(value is Map)) Fiber.abort("Recipe property %(displayName) must be a table of strings.")
		for (entry in value) {
			if (!(entry.value is String)) Fiber.abort("Recipe property %(displayName) must be a table of strings.")
			result[entry.key] = entry.value
		}

		return result
	}

	static Boolean(table, name, displayName, defaultValue) {
		if (!table.containsKey(name)) return defaultValue
		var value = table[name]
		if (!(value is Bool)) Fiber.abort("Recipe property %(displayName) must be true or false.")
		return value
	}
}
