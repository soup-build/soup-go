// <copyright file="initialize-defaults-task-unit-tests.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "soup-test" for SoupTest
import "../../extension/tasks/initialize-defaults-task" for InitializeDefaultsTask
import "../../test/assert" for Assert

class InitializeDefaultsTaskUnitTests {
	construct new() {
	}

	RunTests() {
		System.print("InitializeDefaultsTaskUnitTests.Defaults")
		this.Defaults()
		System.print("InitializeDefaultsTaskUnitTests.Parameters")
		this.Parameters()
		System.print("InitializeDefaultsTaskUnitTests.Unsupported")
		this.Unsupported()
	}

	Setup(hostPlatform, parameters) {
		SoupTest.initialize()
		SoupTest.globalState["Context"] = { "HostPlatform": hostPlatform }
		SoupTest.globalState["Parameters"] = parameters
	}

	Defaults() {
		this.Setup("Linux", {})

		InitializeDefaultsTask.evaluate()

		Assert.ListEqual([], SoupTest.logs)
		Assert.ListEqual([], SoupTest.operations)
		Assert.MapEqual(
			{
				"Build": {
					"HostPlatform": "Linux",
					"System": "Unix",
					"Architecture": "x64",
					"Flavor": "Debug",
					"GOOS": "linux",
					"GOARCH": "amd64",
				},
			},
			SoupTest.activeState)
	}

	Parameters() {
		this.Setup("Linux", { "Architecture": "arm64", "Flavor": "Release" })

		InitializeDefaultsTask.evaluate()

		var build = SoupTest.activeState["Build"]
		Assert.Equal("arm64", build["Architecture"])
		Assert.Equal("arm64", build["GOARCH"])
		Assert.Equal("Release", build["Flavor"])
	}

	Unsupported() {
		this.Setup("Windows", {})
		Assert.Aborts("Unsupported Platform: Windows") { InitializeDefaultsTask.evaluate() }

		this.Setup("Linux", { "Architecture": "x86" })
		Assert.Aborts("Unsupported Architecture: x86") { InitializeDefaultsTask.evaluate() }

		this.Setup("Linux", { "Flavor": "Fast" })
		Assert.Aborts("Unknown Flavor: Fast") { InitializeDefaultsTask.evaluate() }
	}
}
