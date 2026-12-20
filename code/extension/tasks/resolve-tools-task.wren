// <copyright file="resolve-tools-task.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "soup" for Soup, SoupTask
import "soup|build-utils:./map-extensions" for MapExtensions

/// <summary>
/// The resolve tools task: finds the Go SDK registered with Soup and records where its tools
/// are.
/// </summary>
class ResolveToolsTask is SoupTask {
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
		"InitializeDefaultsTask",
	] }

	/// <summary>
	/// The Core Execute task
	/// </summary>
	static evaluate() {
		var globalState = Soup.globalState
		var activeState = Soup.activeState

		var properties = ResolveToolsTask.GetSDKProperties("Go", globalState)

		for (name in ["Version", "GoRoot", "GoExecutable", "ToolDirectory", "ModCache"]) {
			if (!properties.containsKey(name) || !(properties[name] is String) || properties[name] == "") {
				Fiber.abort("The Go SDK registration is missing the property %(name).")
			}
		}

		// Go tools are started through /usr/bin/env, which takes a word with "=" for a
		// variable assignment and not for the program to run.
		if (properties["ToolDirectory"].contains("=")) {
			Fiber.abort(
				"The Go SDK property ToolDirectory has '=' in its path, which the Go extension " +
				"does not support: %(properties["ToolDirectory"])")
		}

		var go = MapExtensions.EnsureTable(activeState, "Go")
		go["Version"] = properties["Version"]
		go["GoRoot"] = ResolveToolsTask.EnsureDirectory(properties["GoRoot"])
		go["GoExecutable"] = properties["GoExecutable"]
		go["ToolDirectory"] = ResolveToolsTask.EnsureDirectory(properties["ToolDirectory"])
		go["ModCache"] = ResolveToolsTask.EnsureDirectory(properties["ModCache"])
	}

	static EnsureDirectory(value) {
		return value.endsWith("/") ? value : value + "/"
	}

	static GetSDKProperties(name, globalState) {
		if (globalState.containsKey("SDKs")) {
			for (sdk in globalState["SDKs"]) {
				if (sdk.containsKey("Name") && sdk["Name"] == name) {
					if (!sdk.containsKey("Properties")) {
						Fiber.abort("The %(name) SDK registration has no Properties.")
					}

					return sdk["Properties"]
				}
			}
		}

		Fiber.abort(
			"Missing SDK \"%(name)\". Register the Go toolchain in ~/.soup/local-user-config.sml, see the soup-go README.")
	}
}
