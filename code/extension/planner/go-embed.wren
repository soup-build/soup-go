// <copyright file="go-embed.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "./go-naming" for GoNaming

/// <summary>
/// Builds the embed configuration the Go compiler reads for //go:embed.
///
/// `go list` reports the patterns and the union of the files they select, but not which file
/// belongs to which pattern. That assignment is recomputed here with the rules of cmd/go.
/// </summary>
class GoEmbed {
	/// <summary>
	/// The patterns that apply to a package entry.
	///   the package under test "p [p.test]"     its EmbedPatterns + TestEmbedPatterns
	///   the external test "p_test [p.test]"     XTestEmbedPatterns of the entry "p"; the
	///                                           variant's own pattern lists are empty
	///   everything else                         EmbedPatterns
	/// </summary>
	static Patterns(importPath, package, packages) {
		var forTest = package["ForTest"]
		if (forTest != "" && importPath == forTest + "_test") {
			var base = packages[forTest]
			if (base != null && base["XTestEmbedPatterns"].count > 0) {
				return base["XTestEmbedPatterns"]
			}

			return package["XTestEmbedPatterns"]
		}

		if (forTest != "" && importPath == forTest) {
			var result = []
			var seen = {}
			for (pattern in package["EmbedPatterns"] + package["TestEmbedPatterns"]) {
				if (!seen.containsKey(pattern)) {
					seen[pattern] = true
					result.add(pattern)
				}
			}

			return result
		}

		return package["EmbedPatterns"]
	}

	/// <summary>
	/// The embedcfg JSON document.
	///   patterns   the //go:embed patterns
	///   files      the embedded files, relative to the package directory, "/" separated
	///   directory  the package directory, ending in "/"
	/// </summary>
	static Config(patterns, files, directory) {
		var patternEntries = []
		for (pattern in patterns) {
			var matched = []
			for (file in files) {
				if (GoEmbed.Selects(pattern, file)) matched.add(GoEmbed.Quote(file))
			}

			var list = matched.count == 0 ? "" : GoNaming.JoinLines(matched, ", ")[0..-3]
			patternEntries.add("\t\t%(GoEmbed.Quote(pattern)): [%(list)]")
		}

		var fileEntries = []
		for (file in files) {
			fileEntries.add("\t\t%(GoEmbed.Quote(file)): %(GoEmbed.Quote(directory + file))")
		}

		return "{\n\t\"Patterns\": {\n" + GoEmbed.JoinEntries_(patternEntries) + "\t},\n\t\"Files\": {\n" +
			GoEmbed.JoinEntries_(fileEntries) + "\t}\n}\n"
	}

	/// <summary>
	/// Entries separated by ",\n", the last one followed by "\n" only.
	/// </summary>
	static JoinEntries_(entries) {
		if (entries.count == 0) return ""
		return GoNaming.JoinLines(entries, ",\n")[0..-3] + "\n"
	}

	/// <summary>
	/// Does the pattern select the file?
	/// A pattern selects the files it matches. When it matches a directory it selects every
	/// file below it, except files reached through a name starting with "." or "_"; the "all:"
	/// prefix removes that exception.
	/// </summary>
	static Selects(pattern, file) {
		var all = pattern.startsWith("all:")
		var glob = all ? pattern[4..-1] : pattern
		var globPoints = glob.codePoints.toList

		if (GoEmbed.Match_(globPoints, 0, file.codePoints.toList, 0)) return true

		// Try every parent directory of the file, shortest first
		var parts = file.split("/")
		var directory = ""
		for (i in 0...(parts.count - 1)) {
			directory = i == 0 ? parts[0] : directory + "/" + parts[i]
			if (GoEmbed.Match_(globPoints, 0, directory.codePoints.toList, 0)) {
				if (all) return true
				var hidden = false
				for (j in (i + 1)...parts.count) {
					if (parts[j].startsWith(".") || parts[j].startsWith("_")) hidden = true
				}

				if (!hidden) return true
			}
		}

		return false
	}

	/// <summary>
	/// Go path.Match: "*" and "?" do not cross "/", "[...]" is a character class, "\" escapes.
	/// A malformed pattern matches nothing.
	/// </summary>
	static PathMatch(pattern, name) {
		return GoEmbed.Match_(pattern.codePoints.toList, 0, name.codePoints.toList, 0)
	}

	static Match_(pattern, patternIndex, name, nameIndex) {
		var slash = 0x2F
		while (patternIndex < pattern.count) {
			var c = pattern[patternIndex]
			if (c == 0x2A) {
				// "*": any run of non-separator characters
				while (patternIndex < pattern.count && pattern[patternIndex] == 0x2A) {
					patternIndex = patternIndex + 1
				}

				var index = nameIndex
				while (true) {
					if (GoEmbed.Match_(pattern, patternIndex, name, index)) return true
					if (index >= name.count || name[index] == slash) return false
					index = index + 1
				}
			}

			if (nameIndex >= name.count) return false
			var r = name[nameIndex]

			if (c == 0x3F) {
				// "?": one non-separator character
				if (r == slash) return false
				patternIndex = patternIndex + 1
			} else if (c == 0x5B) {
				// "[": character class, optionally negated with "^"
				patternIndex = patternIndex + 1
				var negated = false
				if (patternIndex < pattern.count && pattern[patternIndex] == 0x5E) {
					negated = true
					patternIndex = patternIndex + 1
				}

				var matched = false
				var ranges = 0
				while (true) {
					if (patternIndex >= pattern.count) return false
					if (pattern[patternIndex] == 0x5D && ranges > 0) {
						patternIndex = patternIndex + 1
						break
					}

					// Low end of the range
					if (pattern[patternIndex] == 0x5C) patternIndex = patternIndex + 1
					if (patternIndex >= pattern.count) return false
					var low = pattern[patternIndex]
					if (low == 0x2D || low == 0x5D) {
						if (pattern[patternIndex - 1] != 0x5C) return false
					}
					patternIndex = patternIndex + 1
					var high = low

					if (patternIndex < pattern.count && pattern[patternIndex] == 0x2D) {
						patternIndex = patternIndex + 1
						if (patternIndex < pattern.count && pattern[patternIndex] == 0x5C) {
							patternIndex = patternIndex + 1
						}
						if (patternIndex >= pattern.count) return false
						high = pattern[patternIndex]
						patternIndex = patternIndex + 1
					}

					if (low <= r && r <= high) matched = true
					ranges = ranges + 1
				}

				if (matched == negated) return false
			} else {
				if (c == 0x5C) {
					// "\": the next character, literally
					patternIndex = patternIndex + 1
					if (patternIndex >= pattern.count) return false
					c = pattern[patternIndex]
				}

				if (c != r) return false
				patternIndex = patternIndex + 1
			}

			nameIndex = nameIndex + 1
		}

		return nameIndex == name.count
	}

	/// <summary>
	/// A JSON string literal.
	/// </summary>
	static Quote(value) {
		if (!value.contains("\\") && !value.contains("\"") && !GoEmbed.HasControl_(value)) {
			return "\"" + value + "\""
		}

		var result = "\""
		for (point in value.codePoints) {
			if (point == 0x22) {
				result = result + "\\\""
			} else if (point == 0x5C) {
				result = result + "\\\\"
			} else if (point == 0x0A) {
				result = result + "\\n"
			} else if (point == 0x0D) {
				result = result + "\\r"
			} else if (point == 0x09) {
				result = result + "\\t"
			} else if (point < 0x20) {
				var digits = "0123456789abcdef"
				result = result + "\\u00" + digits[(point / 16).floor] + digits[point % 16]
			} else {
				result = result + String.fromCodePoint(point)
			}
		}

		return result + "\""
	}

	static HasControl_(value) {
		for (byte in value.bytes) {
			if (byte < 0x20) return true
		}

		return false
	}
}
