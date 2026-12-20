// <copyright file="go-naming.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

/// <summary>
/// Names: how a `go list` package key maps to import paths and file names.
///
/// A key is an import path, optionally followed by a test variant suffix:
///   "example.com/m/p"                          the package as everyone else sees it
///   "example.com/m/p [example.com/m/q.test]"   p recompiled for the test binary of q
/// </summary>
class GoNaming {
	/// <summary>
	/// Longest flat name kept verbatim. File names are limited to 255 bytes on common file
	/// systems and the planner appends suffixes such as ".link.importcfg".
	/// </summary>
	static MaxFlatLength { 200 }

	/// <summary>
	/// The import path of a key: the key without its variant suffix.
	/// </summary>
	static Strip(key) {
		var index = key.indexOf(" [")
		if (index < 0) return key
		return key[0...index]
	}

	/// <summary>
	/// The variant of a key ("q.test" for "p [q.test]"), or null.
	/// </summary>
	static Variant(key) {
		var index = key.indexOf(" [")
		if (index < 0) return null
		return key[(index + 2)..-2]
	}

	static IsVariant(key) { key.indexOf(" [") >= 0 }

	/// <summary>
	/// The file name stem for a key. "/" becomes "," and the variant is appended after "@".
	/// Neither "," nor "@" can appear in an import path, so distinct keys get distinct names.
	/// Names too long for a file name are cut and completed with "@@" (which the rule above
	/// never produces) and a 64 bit checksum of the whole name.
	/// </summary>
	static Flat(key) {
		var result
		var index = key.indexOf(" [")
		if (index < 0) {
			result = key.replace("/", ",")
		} else {
			result = key[0...index].replace("/", ",") + "@" + key[(index + 2)..-2].replace("/", ",")
		}

		if (result.bytes.count > GoNaming.MaxFlatLength) {
			var keep = GoNaming.MaxFlatLength - 18
			// Do not cut a UTF-8 sequence in half
			while (keep > 0 && (result.bytes[keep] & 0xC0) == 0x80) keep = keep - 1
			result = result[0...keep] + "@@" + GoNaming.LongHex(result)
		}

		return result
	}

	/// <summary>
	/// The executable name `go build` gives a main package: the last path element, or the one
	/// before it when the last is a major version such as "v2".
	/// </summary>
	static ExecutableName(importPath) {
		var parts = importPath.split("/")
		var name = parts[-1]
		if (parts.count > 1 && GoNaming.IsMajorVersion_(name)) {
			name = parts[-2]
		}

		return name
	}

	static IsMajorVersion_(value) {
		var bytes = value.bytes
		if (bytes.count < 2 || bytes[0] != 0x76) return false
		for (i in 1...bytes.count) {
			if (bytes[i] < 0x30 || bytes[i] > 0x39) return false
		}
		// As cmd/go: no leading zero (v0, v01), and v1 is not a major version suffix
		if (bytes[1] == 0x30) return false
		return !(bytes.count == 2 && bytes[1] == 0x31)
	}

	/// <summary>
	/// Concatenate strings, each followed by the terminator. Wren's own join appends one item
	/// at a time and copies everything so far on each step, which is quadratic on the link
	/// configuration of a large program; this joins neighbours pairwise instead.
	/// </summary>
	static JoinLines(lines, terminator) {
		if (lines.count == 0) return ""
		var parts = []
		// Leaves: runs of sixteen lines, small enough for the simple join
		var index = 0
		while (index < lines.count) {
			var end = (index + 16).min(lines.count)
			parts.add(lines[index...end].join(terminator) + terminator)
			index = end
		}

		while (parts.count > 1) {
			var merged = []
			var i = 0
			while (i + 1 < parts.count) {
				merged.add(parts[i] + parts[i + 1])
				i = i + 2
			}

			if (i < parts.count) merged.add(parts[i])
			parts = merged
		}

		return parts[0]
	}

	/// <summary>
	/// Sort a list of strings by their bytes, in place. Wren tables have no order of their
	/// own; everything that ends up in a command line or a written file is sorted first so
	/// that the same input always gives the same operations.
	/// </summary>
	static Sort(list) {
		if (list.count > 1) list.sort {|a, b| GoNaming.Less(a, b) }
		return list
	}

	static Less(a, b) {
		var x = a.bytes
		var y = b.bytes
		var count = x.count.min(y.count)
		for (i in 0...count) {
			if (x[i] != y[i]) return x[i] < y[i]
		}

		return x.count < y.count
	}

	/// <summary>
	/// 32 bit FNV-1a of the bytes of a string, continuing from a previous value.
	/// </summary>
	static Checksum(value) { GoNaming.Checksum(2166136261, value) }
	static Checksum(seed, value) {
		var hash = seed
		for (byte in value.bytes) {
			hash = hash ^ byte
			// hash * 16777619 modulo 2^32, without leaving the exact range of a double
			hash = (((hash & 0xFF) << 24) + hash * 403) % 4294967296
		}

		return hash
	}

	/// <summary>
	/// Sixteen hexadecimal digits for a string: two 32 bit checksums started from different
	/// values, for names that must not collide by accident.
	/// </summary>
	static LongHex(value) {
		return GoNaming.Hex(GoNaming.Checksum(value)) + GoNaming.Hex(GoNaming.Checksum(0x9e3779b9, value))
	}

	/// <summary>
	/// Eight lower case hexadecimal digits.
	/// </summary>
	static Hex(value) {
		var digits = "0123456789abcdef"
		var result = ""
		for (i in 0...8) {
			result = digits[value % 16] + result
			value = (value / 16).floor
		}

		return result
	}
}
