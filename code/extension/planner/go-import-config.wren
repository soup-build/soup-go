// <copyright file="go-import-config.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "./go-naming" for GoNaming

/// <summary>
/// Builds the import configuration files the Go compiler and linker read.
/// </summary>
class GoImportConfig {
	/// <summary>
	/// The compile time configuration of one package.
	///   imports    the resolved imports as `go list` reports them (may repeat, may be variants)
	///   importMap  source import path -> resolved key, for vendored and test variant imports
	///   archives   a Fn from key to the archive path
	/// </summary>
	static Compile(imports, importMap, archives) {
		return GoImportConfig.Compile(imports, importMap, archives, false)
	}

	/// <summary>
	/// As above. A main package also gets the runtime package, which the code the compiler
	/// generates for it refers to; cmd/go adds the same line.
	/// </summary>
	static Compile(imports, importMap, archives, isMain) {
		var lines = ["# import config"]

		for (entry in importMap) {
			var target = GoNaming.Strip(entry.value)
			if (target != entry.key) {
				lines.add("importmap %(entry.key)=%(target)")
			}
		}

		// The import map is a table and tables have no order. Keep the file stable.
		if (lines.count > 2) {
			var mapped = lines[1..-1]
			GoNaming.Sort(mapped)
			lines = ["# import config"] + mapped
		}

		var seen = {}
		for (key in imports) {
			if (key == "unsafe" || key == "C") continue
			if (seen.containsKey(key)) continue
			seen[key] = true
			lines.add("packagefile %(GoNaming.Strip(key))=%(archives.call(key))")
		}

		if (isMain && !seen.containsKey("runtime")) {
			lines.add("packagefile runtime=%(archives.call("runtime"))")
		}

		return GoNaming.JoinLines(lines, "\n")
	}

	/// <summary>
	/// The link time configuration of a main package: the package itself under its own key,
	/// then every dependency. A test binary lists the variants it was built from under their
	/// plain import paths.
	/// </summary>
	static Link(key, deps, archives) {
		var lines = ["packagefile %(key)=%(archives.call(key))"]
		for (dependency in deps) {
			if (dependency == "unsafe" || dependency == "C") continue
			lines.add("packagefile %(GoNaming.Strip(dependency))=%(archives.call(dependency))")
		}

		return GoNaming.JoinLines(lines, "\n")
	}
}
