// <copyright file="go-naming-unit-tests.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "../../extension/planner/go-naming" for GoNaming
import "../../test/assert" for Assert

class GoNamingUnitTests {
	construct new() {
	}

	RunTests() {
		System.print("GoNamingUnitTests.Strip")
		this.Strip()
		System.print("GoNamingUnitTests.Flat_Plain")
		this.Flat_Plain()
		System.print("GoNamingUnitTests.Flat_Variants")
		this.Flat_Variants()
		System.print("GoNamingUnitTests.Flat_Injective")
		this.Flat_Injective()
		System.print("GoNamingUnitTests.Flat_Long")
		this.Flat_Long()
		System.print("GoNamingUnitTests.ExecutableName")
		this.ExecutableName()
		System.print("GoNamingUnitTests.Checksum")
		this.Checksum()
		System.print("GoNamingUnitTests.Sort")
		this.Sort()
		System.print("GoNamingUnitTests.JoinLines")
		this.JoinLines()
	}

	Strip() {
		Assert.Equal("fmt", GoNaming.Strip("fmt"))
		Assert.Equal("example.com/m/p", GoNaming.Strip("example.com/m/p [example.com/m/p.test]"))
		Assert.Equal(null, GoNaming.Variant("fmt"))
		Assert.Equal("example.com/m/q.test", GoNaming.Variant("example.com/m/p [example.com/m/q.test]"))
		Assert.False(GoNaming.IsVariant("fmt"))
		Assert.True(GoNaming.IsVariant("p [p.test]"))
	}

	Flat_Plain() {
		Assert.Equal("fmt", GoNaming.Flat("fmt"))
		Assert.Equal("net,http", GoNaming.Flat("net/http"))
		Assert.Equal("github.com,google,uuid", GoNaming.Flat("github.com/google/uuid"))
		Assert.Equal("vendor,golang.org,x,net,dns,dnsmessage", GoNaming.Flat("vendor/golang.org/x/net/dns/dnsmessage"))
		Assert.Equal("example.com,m,p.test", GoNaming.Flat("example.com/m/p.test"))
	}

	Flat_Variants() {
		Assert.Equal(
			"example.com,m,p@example.com,m,p.test",
			GoNaming.Flat("example.com/m/p [example.com/m/p.test]"))
		Assert.Equal(
			"example.com,m,p_test@example.com,m,p.test",
			GoNaming.Flat("example.com/m/p_test [example.com/m/p.test]"))
		Assert.Equal(
			"example.com,m,q@example.com,m,p.test",
			GoNaming.Flat("example.com/m/q [example.com/m/p.test]"))
	}

	Flat_Injective() {
		// "+" is legal in an import path, so it cannot stand for "/"
		var keys = [
			"a/b/c",
			"a/b+c",
			"a+b/c",
			"a+b+c",
			"a/+b",
			"a+/b",
			"a/b",
			"a/b [a/b.test]",
			"a/b_test [a/b.test]",
			"a/b.test",
			"a [b/a.test]",
			"a/b [a.test]",
		]
		var seen = {}
		for (key in keys) {
			var flat = GoNaming.Flat(key)
			Assert.False(flat.contains("/"))
			Assert.False(flat.contains(" "))
			if (seen.containsKey(flat)) {
				Fiber.abort("%(key) and %(seen[flat]) both map to %(flat)")
			}

			seen[flat] = key
		}
	}

	Flat_Long() {
		var long = "example.com/" + "abcdefghij/" * 30 + "p"
		var flat = GoNaming.Flat(long)
		Assert.True(flat.bytes.count <= GoNaming.MaxFlatLength)
		Assert.True(flat.startsWith("example.com,abcdefghij,"))
		// Stable, and different for a different long name
		Assert.Equal(flat, GoNaming.Flat(long))
		Assert.False(flat == GoNaming.Flat(long + "q"))
		// The marker cannot be part of a name that was not cut: "~" could, it is legal in
		// import paths
		Assert.True(flat.contains("@@"))
		Assert.False(flat.contains("~"))
		Assert.Equal(16, flat[(flat.indexOf("@@") + 2)..-1].bytes.count)
		Assert.False(GoNaming.Flat("example.com/a~0123abcd [example.com/q.test]").contains("@@"))
		// A cut never splits a character: "é" is two bytes, and with an odd prefix the limit
		// falls inside one
		for (prefix in ["a", "ab"]) {
			var accented = GoNaming.Flat(prefix + "é" * 150)
			Assert.True(accented.bytes.count <= GoNaming.MaxFlatLength)
			var head = accented[0...accented.indexOf("@@")]
			Assert.Equal(prefix + "é" * ((head.bytes.count - prefix.bytes.count) / 2), head)
			Assert.True(head.bytes.count >= GoNaming.MaxFlatLength - 19)
		}

		Assert.Equal(16, GoNaming.LongHex("x").bytes.count)
		Assert.False(GoNaming.LongHex("x")[0...8] == GoNaming.LongHex("x")[8..-1])
	}

	ExecutableName() {
		Assert.Equal("hello", GoNaming.ExecutableName("example.com/hello"))
		Assert.Equal("a", GoNaming.ExecutableName("example.com/multi/cmd/a"))
		Assert.Equal("tool", GoNaming.ExecutableName("example.com/tool/v2"))
		Assert.Equal("v1", GoNaming.ExecutableName("example.com/tool/v1"))
		Assert.Equal("vx", GoNaming.ExecutableName("example.com/tool/vx"))
		// As cmd/go: v0, v1 and numbers with a leading zero are names, v2 and up are versions
		Assert.Equal("v0", GoNaming.ExecutableName("example.com/tool/v0"))
		Assert.Equal("v01", GoNaming.ExecutableName("example.com/tool/v01"))
		Assert.Equal("tool", GoNaming.ExecutableName("example.com/tool/v10"))
		Assert.Equal("tool", GoNaming.ExecutableName("example.com/tool/v9"))
		Assert.Equal("v", GoNaming.ExecutableName("example.com/tool/v"))
		Assert.Equal("v2", GoNaming.ExecutableName("v2"))
		Assert.Equal("main", GoNaming.ExecutableName("main"))
	}

	Checksum() {
		// Reference values of 32 bit FNV-1a
		Assert.Equal("811c9dc5", GoNaming.Hex(GoNaming.Checksum("")))
		Assert.Equal("e40c292c", GoNaming.Hex(GoNaming.Checksum("a")))
		Assert.Equal("bf9cf968", GoNaming.Hex(GoNaming.Checksum("foobar")))
		Assert.Equal(GoNaming.Checksum("foobar"), GoNaming.Checksum(GoNaming.Checksum("foo"), "bar"))
	}

	Sort() {
		Assert.ListEqual(["a", "a/b", "ab", "b"], GoNaming.Sort(["b", "ab", "a/b", "a"]))
		Assert.ListEqual([], GoNaming.Sort([]))
		Assert.ListEqual(["x"], GoNaming.Sort(["x"]))
	}

	JoinLines() {
		Assert.Equal("", GoNaming.JoinLines([], "\n"))
		Assert.Equal("a\n", GoNaming.JoinLines(["a"], "\n"))
		var lines = []
		var expected = ""
		for (i in 0...101) {
			lines.add("line %(i)")
			expected = expected + "line %(i)\n"
		}

		Assert.Equal(expected, GoNaming.JoinLines(lines, "\n"))
	}
}
