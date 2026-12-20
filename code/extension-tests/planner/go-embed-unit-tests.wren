// <copyright file="go-embed-unit-tests.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "../../extension/planner/go-embed" for GoEmbed
import "../../test/assert" for Assert

class GoEmbedUnitTests {
	construct new() {
	}

	RunTests() {
		System.print("GoEmbedUnitTests.PathMatch")
		this.PathMatch()
		System.print("GoEmbedUnitTests.Selects_File")
		this.Selects_File()
		System.print("GoEmbedUnitTests.Selects_Directory")
		this.Selects_Directory()
		System.print("GoEmbedUnitTests.Selects_Glob")
		this.Selects_Glob()
		System.print("GoEmbedUnitTests.Selects_All")
		this.Selects_All()
		System.print("GoEmbedUnitTests.Patterns")
		this.Patterns()
		System.print("GoEmbedUnitTests.Config")
		this.Config()
		System.print("GoEmbedUnitTests.Quote")
		this.Quote()
	}

	PathMatch() {
		// From the table in Go's path/match_test.go
		var cases = [
			["abc", "abc", true],
			["*", "abc", true],
			["*c", "abc", true],
			["a*", "a", true],
			["a*", "abc", true],
			["a*", "ab/c", false],
			["a*/b", "abc/b", true],
			["a*/b", "a/c/b", false],
			["a*b*c*d*e*/f", "axbxcxdxe/f", true],
			["a*b*c*d*e*/f", "axbxcxdxexxx/f", true],
			["a*b*c*d*e*/f", "axbxcxdxe/xxx/f", false],
			["a*b*c*d*e*/f", "axbxcxdxexxx/fff", false],
			["a*b?c*x", "abxbbxdbxebxczzx", true],
			["a*b?c*x", "abxbbxdbxebxczzy", false],
			["ab[c]", "abc", true],
			["ab[b-d]", "abc", true],
			["ab[e-g]", "abc", false],
			["ab[^c]", "abc", false],
			["ab[^b-d]", "abc", false],
			["ab[^e-g]", "abc", true],
			["a\\*b", "a*b", true],
			["a\\*b", "ab", false],
			["a?b", "a☺b", true],
			["a[^a]b", "a☺b", true],
			["a???b", "a☺b", false],
			["a[^a][^a][^a]b", "a☺b", false],
			["[a-ζ]*", "α", true],
			["*[a-ζ]", "A", false],
			["a?b", "a/b", false],
			["a*b", "a/b", false],
			["[\\]a]", "]", true],
			["[\\-]", "-", true],
			["[x\\-]", "x", true],
			["[x\\-]", "-", true],
			["[x\\-]", "z", false],
			["[\\-x]", "x", true],
			["[\\-x]", "-", true],
			["[\\-x]", "a", false],
			// Malformed patterns match nothing
			["[]a]", "]", false],
			["[-]", "-", false],
			["[x-]", "x", false],
			["[-x]", "x", false],
			["\\", "a", false],
			["[a-b-c]", "a", false],
			["[", "a", false],
			["[^", "a", false],
			["[^bc", "a", false],
			["a[", "a", false],
			["a[", "ab", false],
			["*x", "xxx", true],
			["", "", true],
			["", "a", false],
		]
		for (test in cases) {
			if (GoEmbed.PathMatch(test[0], test[1]) != test[2]) {
				Fiber.abort("PathMatch(%(test[0]), %(test[1])) should be %(test[2])")
			}
		}
	}

	Selects_File() {
		Assert.True(GoEmbed.Selects("greeting.txt", "greeting.txt"))
		Assert.False(GoEmbed.Selects("greeting.txt", "other.txt"))
		Assert.True(GoEmbed.Selects("testdata/golden.txt", "testdata/golden.txt"))
		// A file named directly is embedded even when hidden
		Assert.True(GoEmbed.Selects("templates/_draft.txt", "templates/_draft.txt"))
		Assert.True(GoEmbed.Selects(".config", ".config"))
	}

	Selects_Directory() {
		Assert.True(GoEmbed.Selects("templates", "templates/formal.txt"))
		Assert.True(GoEmbed.Selects("templates", "templates/sub/deep/x.txt"))
		Assert.False(GoEmbed.Selects("templates", "templates2/formal.txt"))
		Assert.False(GoEmbed.Selects("templates", "other/templates/formal.txt"))
		// Hidden files and directories below the matched directory are left out
		Assert.False(GoEmbed.Selects("templates", "templates/_draft.txt"))
		Assert.False(GoEmbed.Selects("templates", "templates/.hidden"))
		Assert.False(GoEmbed.Selects("templates", "templates/_private/x.txt"))
		Assert.False(GoEmbed.Selects("templates", "templates/sub/.git/x"))
		// A hidden element at or above the matched directory does not count
		Assert.True(GoEmbed.Selects("_assets", "_assets/logo.png"))
		Assert.True(GoEmbed.Selects("a/_b", "a/_b/c.txt"))
		Assert.False(GoEmbed.Selects("a/_b", "a/_b/_c.txt"))
	}

	Selects_Glob() {
		Assert.True(GoEmbed.Selects("data/*.json", "data/en.json"))
		Assert.False(GoEmbed.Selects("data/*.json", "data/en.yaml"))
		Assert.False(GoEmbed.Selects("data/*.json", "data/sub/en.json"))
		// A glob that matches a directory selects what is below it
		Assert.True(GoEmbed.Selects("tem*", "templates/formal.txt"))
		Assert.False(GoEmbed.Selects("tem*", "templates/_draft.txt"))
		// A glob that matches the hidden file itself selects it
		Assert.True(GoEmbed.Selects("templates/*", "templates/_draft.txt"))
		Assert.True(GoEmbed.Selects("*", "greeting.txt"))
		Assert.True(GoEmbed.Selects("*", "templates/formal.txt"))
	}

	Selects_All() {
		Assert.True(GoEmbed.Selects("all:templates", "templates/formal.txt"))
		Assert.True(GoEmbed.Selects("all:templates", "templates/_draft.txt"))
		Assert.True(GoEmbed.Selects("all:templates", "templates/.hidden/x"))
		Assert.False(GoEmbed.Selects("all:templates", "other/x"))
		Assert.True(GoEmbed.Selects("all:data/*.json", "data/en.json"))
	}

	Patterns() {
		var base = {
			"ForTest": "",
			"EmbedPatterns": ["a.txt"],
			"TestEmbedPatterns": ["testdata/t.txt", "a.txt"],
			"XTestEmbedPatterns": ["testdata/x.txt"],
		}
		var inPackage = {
			"ForTest": "m/p",
			"EmbedPatterns": ["a.txt"],
			"TestEmbedPatterns": ["testdata/t.txt", "a.txt"],
			"XTestEmbedPatterns": ["testdata/x.txt"],
		}
		var external = {
			"ForTest": "m/p",
			"EmbedPatterns": [],
			"TestEmbedPatterns": [],
			"XTestEmbedPatterns": [],
		}
		var recompiled = {
			"ForTest": "m/q",
			"EmbedPatterns": ["a.txt"],
			"TestEmbedPatterns": ["testdata/t.txt", "a.txt"],
			"XTestEmbedPatterns": ["testdata/x.txt"],
		}
		var packages = {
			"m/p": base,
			"m/p [m/p.test]": inPackage,
			"m/p_test [m/p.test]": external,
			"m/p [m/q.test]": recompiled,
		}

		Assert.ListEqual(["a.txt"], GoEmbed.Patterns("m/p", base, packages))
		Assert.ListEqual(["a.txt", "testdata/t.txt"], GoEmbed.Patterns("m/p", inPackage, packages))
		// The external test variant reports no patterns of its own
		Assert.ListEqual(["testdata/x.txt"], GoEmbed.Patterns("m/p_test", external, packages))
		Assert.ListEqual(["a.txt"], GoEmbed.Patterns("m/p", recompiled, packages))
	}

	Config() {
		var expected =
			"{\n" +
			"\t\"Patterns\": {\n" +
			"\t\t\"all:templates\": [\"templates/_draft.txt\", \"templates/casual.txt\"],\n" +
			"\t\t\"data/*.json\": [\"data/en.json\"],\n" +
			"\t\t\"greeting.txt\": [\"greeting.txt\"],\n" +
			"\t\t\"templates\": [\"templates/casual.txt\"],\n" +
			"\t\t\"missing\": []\n" +
			"\t},\n" +
			"\t\"Files\": {\n" +
			"\t\t\"data/en.json\": \"/src/greet/data/en.json\",\n" +
			"\t\t\"greeting.txt\": \"/src/greet/greeting.txt\",\n" +
			"\t\t\"templates/_draft.txt\": \"/src/greet/templates/_draft.txt\",\n" +
			"\t\t\"templates/casual.txt\": \"/src/greet/templates/casual.txt\"\n" +
			"\t}\n" +
			"}\n"
		Assert.Equal(
			expected,
			GoEmbed.Config(
				["all:templates", "data/*.json", "greeting.txt", "templates", "missing"],
				["data/en.json", "greeting.txt", "templates/_draft.txt", "templates/casual.txt"],
				"/src/greet/"))
	}

	Quote() {
		Assert.Equal("\"plain.txt\"", GoEmbed.Quote("plain.txt"))
		Assert.Equal("\"a\\\"b\\\\c\"", GoEmbed.Quote("a\"b\\c"))
		Assert.Equal("\"a\\nb\\u0001\"", GoEmbed.Quote("a\nb\x01"))
		Assert.Equal("\"it's ☺\"", GoEmbed.Quote("it's ☺"))
	}
}
