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

		// The machine running the build: what the registered Go SDK was installed for
		var hostArchitecture = InitializeDefaultsTask.HostArchitecture(globalState)
		var architecture = hostArchitecture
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

		var goarch = InitializeDefaultsTask.GoArchitecture(architecture)

		// Save the internal parameters
		build["HostPlatform"] = hostPlatform
		build["System"] = system
		build["Architecture"] = architecture
		build["Flavor"] = flavor
		build["GOOS"] = goos
		build["GOARCH"] = goarch
		build["HostGOARCH"] = InitializeDefaultsTask.GoArchitecture(hostArchitecture)
	}

	/// <summary>
	/// The Soup architecture name of the host: from the Arch property of the Go SDK
	/// registration ("amd64", "arm64"), x64 when there is none.
	/// </summary>
	static HostArchitecture(globalState) {
		if (globalState.containsKey("SDKs")) {
			for (sdk in globalState["SDKs"]) {
				if (sdk.containsKey("Name") && sdk["Name"] == "Go" && sdk.containsKey("Properties")) {
					var properties = sdk["Properties"]
					if (properties.containsKey("Arch")) {
						var value = properties["Arch"]
						if (value == "amd64") return "x64"
						if (value == "arm64") return "arm64"
						Fiber.abort("The Go SDK registration has an unsupported Arch: %(value). Expected amd64 or arm64.")
					}
				}
			}
		}

		return "x64"
	}

	static GoArchitecture(architecture) {
		if (architecture == "x64") return "amd64"
		if (architecture == "arm64") return "arm64"
		Fiber.abort("Unsupported Architecture: %(architecture). Expected x64 or arm64.")
	}
}
