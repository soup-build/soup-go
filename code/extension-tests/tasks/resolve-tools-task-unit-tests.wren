// <copyright file="resolve-tools-task-unit-tests.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "soup-test" for SoupTest
import "../../extension/tasks/resolve-tools-task" for ResolveToolsTask
import "../../test/assert" for Assert

class ResolveToolsTaskUnitTests {
	construct new() {
	}

	RunTests() {
		System.print("ResolveToolsTaskUnitTests.Resolve")
		this.Resolve()
		System.print("ResolveToolsTaskUnitTests.MissingSDK")
		this.MissingSDK()
		System.print("ResolveToolsTaskUnitTests.MissingProperty")
		this.MissingProperty()
		System.print("ResolveToolsTaskUnitTests.EqualsInToolDirectory")
		this.EqualsInToolDirectory()
	}

	Properties() {
		return {
			"Version": "1.27.5",
			"GoRoot": "/sdk/go",
			"GoExecutable": "/sdk/go/bin/go",
			"ToolDirectory": "/sdk/go/pkg/tool/linux_amd64/",
			"ModCache": "/home/me/go/pkg/mod",
			"OS": "linux",
			"Arch": "amd64",
		}
	}

	EqualsInToolDirectory() {
		// /usr/bin/env would read such a tool path as a variable assignment
		SoupTest.initialize()
		var properties = this.Properties()
		properties["ToolDirectory"] = "/sdk/a=b/pkg/tool/linux_amd64/"
		SoupTest.globalState["SDKs"] = [{ "Name": "Go", "Properties": properties }]
		Assert.Aborts("ToolDirectory has '=' in its path") { ResolveToolsTask.evaluate() }
	}

	Resolve() {
		SoupTest.initialize()
		SoupTest.globalState["SDKs"] = [
			{ "Name": "GCC", "Properties": {} },
			{ "Name": "Go", "Properties": this.Properties() },
		]

		ResolveToolsTask.evaluate()

		Assert.ListEqual([], SoupTest.logs)
		Assert.ListEqual([], SoupTest.operations)
		// Directories always end in a separator
		Assert.MapEqual(
			{
				"Go": {
					"Version": "1.27.5",
					"GoRoot": "/sdk/go/",
					"GoExecutable": "/sdk/go/bin/go",
					"ToolDirectory": "/sdk/go/pkg/tool/linux_amd64/",
					"ModCache": "/home/me/go/pkg/mod/",
				},
			},
			SoupTest.activeState)
	}

	MissingSDK() {
		SoupTest.initialize()
		SoupTest.globalState["SDKs"] = [{ "Name": "GCC", "Properties": {} }]
		Assert.Aborts("Missing SDK \"Go\"") { ResolveToolsTask.evaluate() }

		SoupTest.initialize()
		Assert.Aborts("Missing SDK \"Go\"") { ResolveToolsTask.evaluate() }
	}

	MissingProperty() {
		var properties = this.Properties()
		properties.remove("ModCache")
		SoupTest.initialize()
		SoupTest.globalState["SDKs"] = [{ "Name": "Go", "Properties": properties }]
		Assert.Aborts("missing the property ModCache") { ResolveToolsTask.evaluate() }
	}
}
