// <copyright file="initialize-defaults-task.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "soup" for Soup, SoupTask
import "soup|build-utils:./map-extensions" for MapExtensions

/// <summary>
/// The initialize defaults task: host platform, architecture and flavor from the parameters,
/// and the GOOS and GOARCH they stand for.
/// </summary>
class InitializeDefaultsTask is SoupTask {
	/// <summary>
	/// Get the run before list
	/// </summary>
	static runBefore { [
		"BuildTask",
	] }

	/// <summary>
	/// Get the run after list
	/// </summary>
	static runAfter { [] }

	/// <summary>
	/// The Core Execute task
	/// </summary>
	static evaluate() {
		var globalState = Soup.globalState
		var activeState = Soup.activeState

		var context = globalState["Context"]
		var parameters = globalState["Parameters"]

		var build = MapExtensions.EnsureTable(activeState, "Build")

		var hostPlatform = context["HostPlatform"]

		var architecture = "x64"
		var flavor = "Debug"
		var system = ""
		var goos = ""
		if (hostPlatform == "Linux") {
			system = "Unix"
			goos = "linux"
		} else {
			// Operations are launched through /usr/bin/env because Soup cannot yet set
			// environment variables on an operation.
			Fiber.abort("Unsupported Platform: %(hostPlatform). The Go extension only runs on Linux.")
		}

		if (parameters.containsKey("Architecture")) {
			architecture = parameters["Architecture"]
		}

		if (parameters.containsKey("Flavor")) {
			flavor = parameters["Flavor"]
		}

		if (flavor != "Debug" && flavor != "Release") {
			Fiber.abort("Unknown Flavor: %(flavor). Expected Debug or Release.")
		}

		var goarch = ""
		if (architecture == "x64") {
			goarch = "amd64"
		} else if (architecture == "arm64") {
			goarch = "arm64"
		} else {
			Fiber.abort("Unsupported Architecture: %(architecture). Expected x64 or arm64.")
		}

		// Save the internal parameters
		build["HostPlatform"] = hostPlatform
		build["System"] = system
		build["Architecture"] = architecture
		build["Flavor"] = flavor
		build["GOOS"] = goos
		build["GOARCH"] = goarch
	}
}
