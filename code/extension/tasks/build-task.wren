// <copyright file="build-task.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "soup" for Soup, SoupTask
import "soup|build-utils:./map-extensions" for MapExtensions
import "../planner/go-loader" for GoLoader
import "../planner/go-naming" for GoNaming
import "../planner/go-planner" for GoPlanner

/// <summary>
/// The build task. It runs twice.
///   Phase 1  creates the loader operation: `go list` describes every package to build.
///   Phase 2  reads what the loader printed, plans the build and creates its operations.
/// </summary>
class BuildTask is SoupTask {
	/// <summary>
	/// Get the run before list
	/// </summary>
	static runBefore { [] }

	/// <summary>
	/// Get the run after list
	/// </summary>
	static runAfter { [
		"InitializeDefaultsTask",
		"ResolveToolsTask",
		"RecipeBuildTask",
	] }

	/// <summary>
	/// The Core Execute task
	/// </summary>
	static evaluate() {
		var globalState = Soup.globalState
		var activeState = Soup.activeState

		var context = globalState["Context"]
		var build = activeState["Build"]
		var go = activeState["Go"]
		var tests = build["Tests"]

		var config = {
			"TargetDirectory": context["TargetDirectory"],
			"PackageDirectory": context["PackageDirectory"],
			"GoRoot": go["GoRoot"],
			"GoExecutable": go["GoExecutable"],
			"ToolDirectory": go["ToolDirectory"],
			"GoVersion": go["Version"],
			"ModCache": go["ModCache"],
			"GOOS": build["GOOS"],
			"GOARCH": build["GOARCH"],
			"Flavor": build["Flavor"],
			"Packages": build["Packages"],
			"Tags": build["Tags"],
			"CompilerFlags": build["CompilerFlags"],
			"LinkerFlags": build["LinkerFlags"],
			"TestsBuild": tests["Build"],
			"TestsRun": tests["Run"],
			"TestsSkipRun": tests["SkipRun"],
			"TestsArguments": tests["Arguments"],
			"TestsTimeout": tests["Timeout"],
			"TestsTempDirectory": tests["TempDirectory"],
			"TestsEnvironment": tests["Environment"],
			"ExecutableNames": build["Executables"],
		}

		if (!globalState.containsKey("Preprocessors")) {
			BuildTask.CreateLoader(globalState, config)
		} else {
			BuildTask.CreateBuild(globalState, build, config)
		}
	}

	/// <summary>
	/// Phase 1
	/// </summary>
	static CreateLoader(globalState, config) {
		var fingerprint = GoLoader.Fingerprint(globalState["FileSystem"])
		Soup.createPreprocessorOperation(
			"Load Go packages",
			GoPlanner.Environment,
			GoLoader.Arguments(config, fingerprint),
			config["PackageDirectory"],
			[])
	}

	/// <summary>
	/// Phase 2
	/// </summary>
	static CreateBuild(globalState, build, config) {
		var preprocessors = globalState["Preprocessors"]
		if (preprocessors.count != 1) {
			Fiber.abort("Expected the result of one loader operation, found %(preprocessors.count).")
		}

		var result = preprocessors[0]["Result"]
		config["RealTargetDirectory"] = GoLoader.RealTargetDirectory(result)
		var packages = GoLoader.Decode(result, config["PackageDirectory"], config["TargetDirectory"])
		if (packages.count == 0) {
			Fiber.abort("The Packages patterns %(config["Packages"]) match no Go packages.")
		}

		var configuration = BuildTask.Configuration(config)
		config["ExternalArchives"] = BuildTask.ExternalArchives(globalState, configuration)

		// A test binary for another architecture cannot run here. Messages of a task are not
		// shown by `soup build`, the title of an operation is: one that does nothing says so.
		var testsNotRun = null
		if (config["TestsRun"] && build["GOARCH"] != build["HostGOARCH"]) {
			testsNotRun = "Tests are built but not run: the target architecture is %(build["GOARCH"]), " +
				"this machine is %(build["HostGOARCH"])"
			Soup.warning(testsNotRun)
			config["TestsRun"] = false
		}

		var plan = GoPlanner.new(config).Plan(packages)

		for (operation in plan["Operations"]) {
			Soup.createOperation(
				operation.Title,
				operation.Executable,
				operation.Arguments,
				operation.WorkingDirectory,
				operation.DeclaredInput,
				operation.DeclaredOutput)
		}

		if (testsNotRun != null) {
			Soup.createOperation(testsNotRun, GoPlanner.Environment, ["true", testsNotRun], config["TargetDirectory"], [], [])
		}

		Soup.info("Go packages: %(packages.count), operations: %(plan["Operations"].count)")

		// Publish what downstream recipes and `soup run` need
		var sharedState = Soup.sharedState
		sharedState["Language"] = "Go"
		var sharedBuild = MapExtensions.EnsureTable(sharedState, "Build")
		sharedBuild["Config"] = configuration
		sharedBuild["Executables"] = plan["Executables"]
		sharedBuild["TestExecutables"] = plan["TestExecutables"]
		sharedBuild["StandardArchives"] = plan["StandardArchives"]

		var executables = plan["Executables"]
		var runExecutable = null
		if (build.containsKey("Run")) {
			if (!executables.containsKey(build["Run"])) {
				Fiber.abort(
					"Recipe property Run names %(build["Run"]), which is not a main package of this build. " +
					"Main packages: %(executables.keys.toList)")
			}

			runExecutable = executables[build["Run"]]
		} else if (executables.count == 1) {
			runExecutable = executables.values.toList[0]
		}

		if (runExecutable != null) {
			sharedBuild["RunExecutable"] = runExecutable
			sharedBuild["RunArguments"] = []
		}
	}

	/// <summary>
	/// Everything a standard library archive depends on besides its sources. Archives are only
	/// shared between recipes with the same configuration.
	/// </summary>
	static Configuration(config) {
		var tags = GoNaming.Sort(config["Tags"].toList).join(",")
		return "%(config["GOOS"])/%(config["GOARCH"])/go%(config["GoVersion"])/%(config["GoRoot"])/%(tags)"
	}

	/// <summary>
	/// The standard library archives published by Go recipes this one depends on.
	/// </summary>
	static ExternalArchives(globalState, configuration) {
		var result = {}
		var dependencies = globalState["Dependencies"]
		if (!dependencies.containsKey("Runtime")) return result

		for (entry in dependencies["Runtime"]) {
			var dependency = entry.value
			if (!dependency.containsKey("SharedState")) continue
			var sharedState = dependency["SharedState"]
			if (!sharedState.containsKey("Build")) continue
			var sharedBuild = sharedState["Build"]
			if (!sharedBuild.containsKey("StandardArchives")) continue

			var theirs = sharedBuild.containsKey("Config") ? sharedBuild["Config"] : ""
			if (theirs != configuration) {
				Fiber.abort(
					"Dependency %(entry.key) was built with the Go configuration '%(theirs)', " +
					"this recipe needs '%(configuration)'. Standard library archives cannot be shared.")
			}

			for (archive in sharedBuild["StandardArchives"]) {
				result[archive.key] = archive.value
			}
		}

		return result
	}
}
