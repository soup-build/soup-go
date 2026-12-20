// <copyright file="go-import-config-unit-tests.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "../../extension/planner/go-import-config" for GoImportConfig
import "../../extension/planner/go-naming" for GoNaming
import "../../test/assert" for Assert

class GoImportConfigUnitTests {
	construct new() {
		_archives = Fn.new {|key| "/obj/" + GoNaming.Flat(key) + ".a" }
	}

	RunTests() {
		System.print("GoImportConfigUnitTests.Compile_Plain")
		this.Compile_Plain()
		System.print("GoImportConfigUnitTests.Compile_SkipsUnsafeAndDuplicates")
		this.Compile_SkipsUnsafeAndDuplicates()
		System.print("GoImportConfigUnitTests.Compile_VendoredImportMap")
		this.Compile_VendoredImportMap()
		System.print("GoImportConfigUnitTests.Compile_TestVariant")
		this.Compile_TestVariant()
		System.print("GoImportConfigUnitTests.Compile_Main")
		this.Compile_Main()
		System.print("GoImportConfigUnitTests.Link")
		this.Link()
	}

	Compile_Plain() {
		Assert.Equal(
			"# import config\n" +
			"packagefile fmt=/obj/fmt.a\n" +
			"packagefile net/http=/obj/net,http.a\n",
			GoImportConfig.Compile(["fmt", "net/http"], {}, _archives))
		Assert.Equal("# import config\n", GoImportConfig.Compile([], {}, _archives))
	}

	Compile_SkipsUnsafeAndDuplicates() {
		Assert.Equal(
			"# import config\n" +
			"packagefile embed=/obj/embed.a\n" +
			"packagefile os=/obj/os.a\n",
			GoImportConfig.Compile(["embed", "unsafe", "os", "embed", "C"], {}, _archives))
	}

	Compile_VendoredImportMap() {
		// As for the standard library package net
		Assert.Equal(
			"# import config\n" +
			"importmap golang.org/x/net/dns/dnsmessage=vendor/golang.org/x/net/dns/dnsmessage\n" +
			"importmap golang.org/x/sys/cpu=vendor/golang.org/x/sys/cpu\n" +
			"packagefile context=/obj/context.a\n" +
			"packagefile vendor/golang.org/x/net/dns/dnsmessage=/obj/vendor,golang.org,x,net,dns,dnsmessage.a\n" +
			"packagefile vendor/golang.org/x/sys/cpu=/obj/vendor,golang.org,x,sys,cpu.a\n",
			GoImportConfig.Compile(
				["context", "vendor/golang.org/x/net/dns/dnsmessage", "vendor/golang.org/x/sys/cpu"],
				{
					"golang.org/x/sys/cpu": "vendor/golang.org/x/sys/cpu",
					"golang.org/x/net/dns/dnsmessage": "vendor/golang.org/x/net/dns/dnsmessage",
				},
				_archives))
	}

	Compile_TestVariant() {
		// The external test package imports the recompiled package under its plain name.
		// The import map entry only renames to the variant and writes no importmap line.
		Assert.Equal(
			"# import config\n" +
			"packagefile m/greet=/obj/m,greet@m,greet.test.a\n" +
			"packagefile testing=/obj/testing.a\n",
			GoImportConfig.Compile(
				["m/greet [m/greet.test]", "testing"],
				{ "m/greet": "m/greet [m/greet.test]" },
				_archives))
	}

	Compile_Main() {
		Assert.Equal(
			"# import config\n" +
			"packagefile fmt=/obj/fmt.a\n" +
			"packagefile runtime=/obj/runtime.a\n",
			GoImportConfig.Compile(["fmt"], {}, _archives, true))
		// Not twice
		Assert.Equal(
			"# import config\n" +
			"packagefile runtime=/obj/runtime.a\n",
			GoImportConfig.Compile(["runtime"], {}, _archives, true))
	}

	Link() {
		Assert.Equal(
			"packagefile m/greet.test=/obj/m,greet.test.a\n" +
			"packagefile m/greet=/obj/m,greet@m,greet.test.a\n" +
			"packagefile m/greet_test=/obj/m,greet_test@m,greet.test.a\n" +
			"packagefile runtime=/obj/runtime.a\n",
			GoImportConfig.Link(
				"m/greet.test",
				["m/greet [m/greet.test]", "m/greet_test [m/greet.test]", "runtime", "unsafe"],
				_archives))
	}
}
