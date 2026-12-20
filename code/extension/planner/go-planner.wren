// <copyright file="go-planner.wren" company="Soup">
// Copyright (c) Soup. All rights reserved.
// </copyright>

import "./go-embed" for GoEmbed
import "./go-import-config" for GoImportConfig
import "./go-loader" for GoLoader
import "./go-naming" for GoNaming
import "./go-operation" for GoOperation

/// <summary>
/// The planner: turns the package table printed by the loader into build operations.
/// It never touches the Soup API or the file system, so the same input gives the same plan.
///
/// Configuration (all directories end in "/"):
///   TargetDirectory   where everything is written
///   GoRoot            the Go installation
///   ToolDirectory     compile, asm and link for the host
///   GoVersion         "1.27.5"
///   ModCache          the module cache
///   GOOS, GOARCH      the target platform
///   Flavor            "Debug" or "Release"
///   CompilerFlags     extra compile flags for packages of the main module
///   LinkerFlags       extra link flags
///   ExecutableNames   import path -> file name, overriding the default name of a binary
///   TestsRun          run the test binaries
///   TestsSkipRun      import paths, or prefixes ending in "/...", of tests that are not run
///   TestsArguments    extra arguments for every test binary
///   TestsTimeout      for example "10m"
///   TestsTempDirectory  TMPDIR of test runs; "" for a directory per test below the target
///   RealTargetDirectory the target directory as a real path, to name temporary directories
///
/// A package entry is what GoLoader.Decode returns.
///   TestsEnvironment  name -> value, extra environment variables for test runs
///   ExternalArchives  key -> archive already built by another recipe
/// </summary>
class GoPlanner {
	construct new(config) {
		_config = config
		_target = config["TargetDirectory"]
		_objectDirectory = _target + "obj/"
		_binaryDirectory = _target + "bin/"
		_testDirectory = _target + "test/"
		_testTempDirectory = _target + "t/"
		_testMainDirectory = _target + "testmain/"
		_goRoot = config["GoRoot"]
		_compile = config["ToolDirectory"] + "compile"
		_asm = config["ToolDirectory"] + "asm"
		_link = config["ToolDirectory"] + "link"
		_external = config["ExternalArchives"]
		_architectureDefines = GoPlanner.ArchitectureDefines(config["GOARCH"])
		_languageVersion = GoPlanner.LanguageVersion(config["GoVersion"])
		// Every Go tool is told the target platform. The tools in ToolDirectory are built for
		// the host and produce code for whatever GOOS and GOARCH name.
		_toolPrefix = GoLoader.WithoutHome +
			["GOOS=" + config["GOOS"], "GOARCH=" + config["GOARCH"]] +
			GoLoader.Architecture(config["GOARCH"])
	}

	/// <summary>
	/// The launcher of every operation that needs its environment changed. Soup cannot set
	/// environment variables on an operation yet.
	/// </summary>
	static Environment { "/usr/bin/env" }

	/// <summary>
	/// The command of an operation as cmd/go would print it: without the launcher and what
	/// the launcher consumes. For comparing a plan with `go build -n`.
	/// </summary>
	static ToolCommandLine(operation) {
		var arguments = operation.Arguments
		var index = 0
		if (operation.Executable == GoPlanner.Environment) {
			while (index < arguments.count) {
				if (arguments[index] == "-u") {
					index = index + 2
				} else if (!arguments[index].startsWith("/") && arguments[index].contains("=")) {
					index = index + 1
				} else {
					break
				}
			}

			return arguments[index..-1].join(" ")
		}

		return ([operation.Executable] + arguments).join(" ")
	}

	/// <summary>
	/// Standard library packages whose Go files declare functions implemented elsewhere without
	/// having assembly files of their own. cmd/go leaves -complete off for them.
	/// (cmd/go/internal/work/gc.go)
	/// </summary>
	static IncompleteStandardPackages_ {
		if (__incomplete == null) {
			__incomplete = {
				"bytes": true,
				"internal/poll": true,
				"net": true,
				"os": true,
				"runtime/metrics": true,
				"runtime/pprof": true,
				"runtime/trace": true,
				"sync": true,
				"syscall": true,
				"time": true,
			}
		}

		return __incomplete
	}

	/// <summary>
	/// The -D flags the assembler gets for the architecture, at the default feature level.
	/// </summary>
	static ArchitectureDefines(architecture) {
		if (architecture == "amd64") return ["-D", "GOAMD64_v1"]
		if (architecture == "arm64") return []
		Fiber.abort("Unsupported GOARCH: %(architecture)")
	}

	/// <summary>
	/// "1.27.5" -> "1.27". An empty version is a module without a go directive: go 1.16.
	/// </summary>
	static LanguageVersion(version) {
		if (version == "") return "1.16"
		var parts = version.split(".")
		if (parts.count < 2) return version
		// Drop pre-release suffixes such as "1.27rc1"
		var minor = ""
		for (byte in parts[1].bytes) {
			if (byte < 0x30 || byte > 0x39) break
			minor = minor + String.fromByte(byte)
		}

		return parts[0] + "." + minor
	}

	/// <summary>
	/// The archive every importer of the key reads.
	/// </summary>
	Archive(key) {
		var external = _external[key]
		if (external != null) return external
		return _objectDirectory + GoNaming.Flat(key) + ".a"
	}

	/// <summary>
	/// Plan the build of every package in the table.
	/// Returns:
	///   Operations        the operations, directories first
	///   Executables       import path -> binary
	///   TestExecutables   import path of the tested package -> test binary
	///   StandardArchives  import path -> archive, for standard library packages built here
	/// </summary>
	Plan(packages) {

		_packages = packages
		_operations = []
		_directories = [_objectDirectory]
		_executables = {}
		_testExecutables = {}
		_standardArchives = {}
		_needsSymabisInclude = false
		_hasTestRuns = false
		_scratchNames = {}
		_archive = Fn.new {|key| this.Archive(key) }

		var keys = GoNaming.Sort(packages.keys.toList)

		// Regular main packages first: their file names depend on each other
		var mains = []
		for (key in keys) {
			if (GoPlanner.IsLinked(packages[key]) && !packages[key]["TestMain"]) mains.add(key)
		}

		var names = this.ExecutableNames_(mains)
		this.NameTestDirectories_(keys)

		for (key in keys) {
			if (key == "unsafe") continue
			if (_external.containsKey(key)) continue

			var package = packages[key]

			// A directory holding only test files is listed without Go files. There is
			// nothing to compile and nothing can import it; `go build` skips it as well.
			if (package["GoFiles"].count == 0) continue

			this.PlanPackage_(key, package)
			if (GoPlanner.IsLinked(package)) {
				this.PlanLink_(key, package, names)
			} else if (package["Standard"] && !GoNaming.IsVariant(key)) {
				_standardArchives[key] = this.Archive(key)
			}
		}

		var setup = []
		if (_needsSymabisInclude) {
			_directories.add(this.SymabisIncludeDirectory_)
			setup.add(GoOperation.WriteFile(_target, this.SymabisIncludeDirectory_ + "go_asm.h", ""))
		}

		setup.insert(0, this.DirectoriesOperation_(GoNaming.Sort(_directories)))

		return {
			"Operations": setup + _operations,
			"Executables": _executables,
			"TestExecutables": _testExecutables,
			"StandardArchives": _standardArchives,
		}
	}

	/// <summary>
	/// Is the entry linked into a binary? A package named main is, unless it is the copy of a
	/// main package recompiled for its own tests ("p [p.test]"), which cmd/go compiles as an
	/// ordinary library under its import path.
	/// </summary>
	static IsLinked(package) { package["Name"] == "main" && package["ForTest"] == "" }

	/// <summary>
	/// The file name of every regular main package: the name from ExecutableNames, else the
	/// last path element when no other main package has the same, else the flat import path.
	/// </summary>
	ExecutableNames_(mains) {
		var overrides = _config["ExecutableNames"]
		for (key in overrides.keys) {
			if (!mains.contains(key)) {
				Fiber.abort(
					"Recipe property Executables names %(key), which is not a main package of this build. " +
					"Main packages: %(mains)")
			}
		}

		var counts = {}
		for (key in mains) {
			var name = GoNaming.ExecutableName(key)
			counts[name] = (counts[name] || 0) + 1
		}

		var names = {}
		var owners = {}
		for (key in mains) {
			var name = GoNaming.ExecutableName(key)
			if (overrides.containsKey(key)) {
				name = overrides[key]
			} else if (counts[name] > 1) {
				name = GoNaming.Flat(key)
			}

			if (owners.containsKey(name)) {
				Fiber.abort(
					"Main packages %(owners[name]) and %(key) would both be written to bin/%(name). " +
					"Give them different names with the recipe property Executables.")
			}

			owners[name] = key
			names[key] = name
		}

		return names
	}

	/// <summary>
	/// The directory names of every test binary: its scratch space below the target
	/// directory, from a checksum of its flat name, and its temporary directory, from a
	/// checksum of the real path of the target directory and its flat name - different for
	/// every checkout, user, flavor and architecture. Eight hexadecimal digits, or sixteen
	/// for the names whose eight would be the same in this build. A name depends on the
	/// import paths in the build only, never on their order.
	/// </summary>
	NameTestDirectories_(keys) {
		var tests = []
		for (key in keys) {
			if (_packages[key]["TestMain"]) tests.add(key)
		}

		_scratchNames = GoPlanner.ShortNames(tests, "")
		_temporaryNames = GoPlanner.ShortNames(tests, _config["RealTargetDirectory"])
	}

	static ShortNames(keys, prefix) {
		return GoPlanner.ShortNames(keys, prefix) {|value| GoNaming.Hex(GoNaming.Checksum(value)) }
	}

	/// <summary>
	/// With the function that gives the eight digits of a name, for tests.
	/// </summary>
	static ShortNames(keys, prefix, hash) {
		var counts = {}
		for (key in keys) {
			var short = hash.call(prefix + GoNaming.Flat(key))
			counts[short] = (counts[short] || 0) + 1
		}

		var names = {}
		for (key in keys) {
			var value = prefix + GoNaming.Flat(key)
			var short = hash.call(value)
			names[key] = counts[short] > 1 ? GoNaming.LongHex(value) : short
		}

		return names
	}

	/// <summary>
	/// The -lang of a package, as cmd/go chooses it: the go directive of its module ("1.16"
	/// when the module has none), or the version of the toolchain for the standard library
	/// and for a package that belongs to no module.
	/// </summary>
	Language_(package) {
		if (package["Standard"] || !package["Module"]) return _languageVersion
		return GoPlanner.LanguageVersion(package["GoVersion"])
	}

	SymabisIncludeDirectory_ { _objectDirectory + "symabis-include/" }
	TestMainDirectory_ { _testMainDirectory }

	/// <summary>
	/// The shell script of the pack step: "$1" becomes a copy of the archive "$2" with every
	/// further argument appended as an archive entry. This is the only copy of the script.
	///
	/// The Go distribution ships no prebuilt pack tool, and building one with `go build` is an
	/// operation Soup can never consider up to date (its work directory is gone afterwards).
	/// The step is simple enough to do without: an entry is a 60 byte header - name (16),
	/// modification time (12), owner (6), group (6), mode (8, octal), size (10), "`\n" - then
	/// the bytes, padded with a zero byte to an even length. Time, owner and group are 0 as
	/// `go tool pack r` writes them; the mode is always 644 where pack copies the mode of the
	/// file. Names are cut to 16 bytes like pack does, keeping a ".syso" ending (pack cuts at
	/// a character boundary, which only differs for non-ASCII names). The padding byte is
	/// written when the archive has an odd length after the entry, which is pack's rule.
	/// </summary>
	static PackScript {
		return "set -e; out=$1; shift; cat \"$1\" > \"$out\"; shift; " +
			"for f in \"$@\"; do n=${f##*/}; s=$(wc -c < \"$f\"); " +
			"case $n in *.syso) [ ${#n} -le 16 ] || n=$(printf '\%.11s' \"$n\").syso;; esac; " +
			"printf '\%-16.16s\%-12d\%-6d\%-6d\%-8o\%-10d`\\n' \"$n\" 0 0 0 420 \"$s\" >> \"$out\"; " +
			"cat \"$f\" >> \"$out\"; " +
			"[ $(($(wc -c < \"$out\") \% 2)) -eq 0 ] || printf '\\000' >> \"$out\"; done"
	}

	/// <summary>
	/// importcfg, embedcfg, compile and, with assembly or object files, symabis, asm and pack.
	/// </summary>
	PlanPackage_(key, package) {
		var importPath = GoNaming.Strip(key)
		var flat = GoNaming.Flat(key)
		var directory = package["Dir"] + "/"
		var archive = _objectDirectory + flat + ".a"
		var assemblyFiles = package["SFiles"]
		var objectFiles = package["SysoFiles"]
		var hasAssembly = assemblyFiles.count > 0
		var needsPack = hasAssembly || objectFiles.count > 0
		var standard = package["Standard"]
		var isMain = GoPlanner.IsLinked(package)
		var packagePath = isMain ? "main" : importPath

		// importcfg
		var importConfig = _objectDirectory + flat + ".importcfg"
		_operations.add(GoOperation.WriteFile(
			_target,
			importConfig,
			GoImportConfig.Compile(package["Imports"], package["ImportMap"], _archive, isMain)))

		var inputs = []
		var sources = []
		var trimPath = _objectDirectory + "=>"
		for (file in package["GoFiles"]) {
			if (file.startsWith("/")) {
				// A file generated by the loader: the test main, kept in the Go cache. The go
				// command refreshes the time stamp of cache entries it uses, so compiling the
				// cached file would recompile and relink every test whenever the loader reruns.
				// Compile a copy that is only written when the content differs.
				var copy = this.TestMainCopy_(key, flat, file)
				sources.add(copy)
				inputs.add(copy)
				trimPath = copy + "=>_testmain.go;" + trimPath
			} else {
				sources.add("./" + file)
				inputs.add(directory + file)
			}
		}

		inputs.add(importConfig)

		// embedcfg
		var embedConfig = null
		var embedFiles = package["EmbedFiles"]
		if (embedFiles.count > 0) {
			embedConfig = _objectDirectory + flat + ".embedcfg"
			_operations.add(GoOperation.WriteFile(
				_target,
				embedConfig,
				GoEmbed.Config(GoEmbed.Patterns(importPath, package, _packages), embedFiles, directory)))
			inputs.add(embedConfig)
			for (file in embedFiles) inputs.add(directory + file)
		}

		var seen = {}
		for (dependency in package["Imports"]) {
			if (dependency == "unsafe" || dependency == "C" || seen.containsKey(dependency)) continue
			seen[dependency] = true
			inputs.add(this.Archive(dependency))
		}

		if (isMain && !seen.containsKey("runtime")) inputs.add(this.Archive("runtime"))

		// symabis
		var assemblyDirectory = null
		var symabis = null
		var assemblerArguments = null
		if (hasAssembly) {
			assemblyDirectory = _objectDirectory + flat + ".asm/"
			_directories.add(assemblyDirectory)
			_needsSymabisInclude = true

			assemblerArguments = [
				"-p", packagePath,
				"-trimpath", _objectDirectory + "=>",
			]
			var assemblerDefines = [
				"-I", _goRoot + "pkg/include",
				"-D", "GOOS_" + _config["GOOS"],
				"-D", "GOARCH_" + _config["GOARCH"],
			]
			if (standard) assemblerDefines.add("-std")
			assemblerDefines = assemblerDefines + _architectureDefines

			symabis = _objectDirectory + flat + ".symabis"
			var symabisInputs = [this.SymabisIncludeDirectory_ + "go_asm.h"]
			var symabisSources = []
			for (file in assemblyFiles) {
				symabisSources.add("./" + file)
				symabisInputs.add(directory + file)
			}

			_operations.add(GoOperation.new(
				"Symabis %(key)",
				GoPlanner.Environment,
				_toolPrefix + [_asm] + assemblerArguments + ["-I", this.SymabisIncludeDirectory_] + assemblerDefines +
					["-gensymabis", "-o", symabis] + symabisSources,
				directory,
				symabisInputs,
				[symabis]))

			assemblerArguments = assemblerArguments + ["-I", assemblyDirectory] + assemblerDefines
			inputs.add(symabis)
		}

		// compile
		var compileOutput = archive
		if (needsPack) {
			compileOutput = hasAssembly ?
				assemblyDirectory + "compile.a" : _objectDirectory + flat + ".compile.a"
		}

		var arguments = [
			"-o", compileOutput,
			"-trimpath", trimPath,
			"-p", packagePath,
			"-lang=go" + this.Language_(package),
		]
		if (standard) arguments.add("-std")
		if (!needsPack && !(standard && GoPlanner.IncompleteStandardPackages_.containsKey(importPath))) {
			arguments.add("-complete")
		}

		arguments.add("-goversion")
		arguments.add("go" + _config["GoVersion"])
		if (hasAssembly) {
			arguments.add("-symabis")
			arguments.add(symabis)
		}

		arguments.add("-c=4")
		if (package["MainModule"]) {
			if (_config["Flavor"] == "Debug") {
				arguments.add("-N")
				arguments.add("-l")
			}

			for (flag in _config["CompilerFlags"]) arguments.add(flag)
		}

		arguments.add("-nolocalimports")
		arguments.add("-importcfg")
		arguments.add(importConfig)
		if (embedConfig != null) {
			arguments.add("-embedcfg")
			arguments.add(embedConfig)
		}

		arguments.add("-pack")
		var outputs = [compileOutput]
		var assemblyHeader = null
		if (hasAssembly) {
			assemblyHeader = assemblyDirectory + "go_asm.h"
			arguments.add("-asmhdr")
			arguments.add(assemblyHeader)
			outputs.add(assemblyHeader)
		}

		_operations.add(GoOperation.new(
			"Compile %(key)",
			GoPlanner.Environment,
			_toolPrefix + [_compile] + arguments + sources,
			directory,
			inputs,
			outputs))

		if (!needsPack) return

		// asm, one operation per file
		var packInputs = [compileOutput]
		var packObjects = []
		for (file in assemblyFiles) {
			var object = assemblyDirectory + file[0..-3] + ".o"
			_operations.add(GoOperation.new(
				"Assemble %(key) %(file)",
				GoPlanner.Environment,
				_toolPrefix + [_asm] + assemblerArguments + ["-o", object, "./" + file],
				directory,
				[directory + file, assemblyHeader],
				[object]))
			packInputs.add(object)
			packObjects.add(object)
		}

		for (file in objectFiles) {
			packInputs.add(directory + file)
			packObjects.add(directory + file)
		}

		// pack: the archive must be the output of exactly one operation, so the compiled
		// archive is copied and the objects are appended to the copy.
		_operations.add(GoOperation.new(
			"Pack %(key)",
			"/bin/sh",
			["-c", GoPlanner.PackScript, "sh", archive, compileOutput] + packObjects,
			directory,
			packInputs,
			[archive]))
	}

	/// <summary>
	/// The operation copying a generated test main out of the Go cache. Returns the copy.
	/// </summary>
	TestMainCopy_(key, flat, file) {
		if (!_directories.contains(_testMainDirectory)) _directories.add(_testMainDirectory)
		var copy = _testMainDirectory + flat + ".go"
		_operations.add(GoOperation.new(
			"Copy test main %(key)",
			"/bin/sh",
			["-c", "cmp -s \"$1\" \"$2\" || cp \"$1\" \"$2\"", "sh", file, copy],
			_target,
			[file],
			[copy]))
		return copy
	}

	/// <summary>
	/// Link a main package, and run it when it is a test binary that should run.
	/// </summary>
	PlanLink_(key, package, names) {
		var flat = GoNaming.Flat(key)
		var isTest = package["TestMain"]
		var output
		if (isTest) {
			if (_testExecutables.count == 0) _directories.add(_testDirectory)
			output = _testDirectory + flat
			_testExecutables[key[0..-6]] = output
		} else {
			if (_executables.count == 0) _directories.add(_binaryDirectory)
			output = _binaryDirectory + names[key]
			_executables[key] = output
		}

		var importConfig = _objectDirectory + flat + ".link.importcfg"
		var archive = this.Archive(key)
		var deps = package["Deps"]
		_operations.add(GoOperation.WriteFile(
			_target,
			importConfig,
			GoImportConfig.Link(key, deps, _archive)))

		var inputs = [importConfig, archive]
		for (dependency in deps) {
			if (dependency == "unsafe" || dependency == "C") continue
			inputs.add(this.Archive(dependency))
		}

		// The linker records GOROOT in the binary; cmd/go passes it through the environment.
		var arguments = _toolPrefix + [
			"GOROOT=" + GoPlanner.TrimSeparator_(_goRoot),
			_link,
			"-o", output,
			"-importcfg", importConfig,
		]
		if (package["DefaultGODEBUG"] != "") {
			arguments.add("-X=runtime.godebugDefault=" + package["DefaultGODEBUG"])
		}

		arguments.add("-buildmode=exe")
		if (isTest) {
			arguments.add("-X")
			arguments.add("testing.testBinary=1")
		}

		for (flag in _config["LinkerFlags"]) arguments.add(flag)
		arguments.add(archive)

		_operations.add(GoOperation.new(
			"Link %(key)",
			GoPlanner.Environment,
			arguments,
			package["Dir"] + "/",
			inputs,
			[output]))

		if (isTest && _config["TestsRun"] && !this.SkipRun_(key[0..-6])) {
			this.PlanTestRun_(key, package, flat, output)
		}
	}

	/// <summary>
	/// Run a test binary the way `go test` does: in the package directory, with PWD set to it,
	/// the go command on the PATH and a timeout.
	///
	/// HOME is a directory of the test's own below the target directory, "t/<8 hex digits>/".
	/// The name is short and has no commas (the flat package name has): tests put the paths
	/// they are given into unix socket addresses (107 bytes at most) and into comma separated
	/// option strings.
	///
	/// TMPDIR is a directory of the test's own in the system's temporary directory,
	/// "/tmp/sg<8 hex digits>/", unless the recipe says otherwise. A directory below
	/// the target is too long for sockets below t.TempDir() and has ancestors other users
	/// may write to; both break real tests. With TestsTempDirectory "" the test gets its HOME
	/// directory as TMPDIR.
	///
	/// The go command a test may start gets the module cache of the build and no network; the
	/// default, a module cache below HOME, would be empty.
	/// </summary>
	PlanTestRun_(key, package, flat, executable) {
		var scratch = _testTempDirectory + _scratchNames[key] + "/"
		if (!_hasTestRuns) {
			_hasTestRuns = true
			_directories.add(_testTempDirectory)
		}

		_directories.add(scratch)

		// Below a shared temporary directory the test still gets a directory of its own:
		// the test opens its TMPDIR to clean up, which makes it an observed input, and a
		// directory everybody creates files in changes all the time.
		var temporary = scratch
		var base = _config["TestsTempDirectory"]
		if (base != "") {
			temporary = base + "sg" + _temporaryNames[key]
		}

		var environment = _config["TestsEnvironment"]
		for (name in GoPlanner.ReservedTestEnvironment) {
			if (environment.containsKey(name)) {
				Fiber.abort("Tests.Environment may not set %(name): the build sets it for every test run.")
			}
		}

		var arguments = [
			"PWD=" + package["Dir"],
			"PATH=" + _goRoot + "bin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
			"TMPDIR=" + temporary,
			"HOME=" + scratch,
			"GOMODCACHE=" + GoPlanner.TrimSeparator_(_config["ModCache"]),
			"GOPROXY=off",
		]
		for (name in GoNaming.Sort(environment.keys.toList)) {
			arguments.add(name + "=" + environment[name])
		}

		// The launcher gets the two directories as arguments of its own: what it removes
		// never comes from the environment.
		arguments.addAll(["/bin/sh", "-c", GoPlanner.TestScript, "sh", scratch, base == "" ? "" : temporary])
		arguments.add(executable)
		arguments.add("-test.paniconexit0")
		arguments.add("-test.timeout=" + _config["TestsTimeout"])
		for (argument in _config["TestsArguments"]) arguments.add(argument)

		_operations.add(GoOperation.new(
			"Test %(key[0..-6])",
			GoPlanner.Environment,
			arguments,
			package["Dir"] + "/",
			[executable],
			[]))
	}

	/// <summary>
	/// Variables of a test run that Tests.Environment may not set. HOME and TMPDIR are
	/// directories the launcher empties and removes; PWD has to be the working directory.
	/// Everything else may be overridden, PATH, GOMODCACHE and GOPROXY included.
	/// </summary>
	static ReservedTestEnvironment { ["HOME", "PWD", "TMPDIR"] }

	/// <summary>
	/// The launcher of a test run: sh -c <script> sh <home> <temporary or ""> <test> [arguments].
	///
	/// It empties the HOME directory of the test, removes its temporary directory and makes
	/// that again with mode 700, runs the test, cleans both the same way again and exits with
	/// the status of the test (128 + n when signal n ended it). Nothing of a run is left for
	/// the next one, and nothing stays in the shared temporary directory.
	///
	/// - The directories are arguments, not $HOME and $TMPDIR, and the script only touches
	///   names of the shape the planner gives them (".../t/<hex>/", "/.../sg<hex>", 8 or 16
	///   digits): whatever reaches it, it cannot be made to remove something else.
	/// - chmod before removing: Go tests leave read-only trees (module caches).
	/// - mkdir without -p: when the name is taken and could not be removed (somebody else's
	///   directory, or a link, in a shared /tmp), the operation fails instead of using it.
	/// - Exit status 125 is the launcher's own failure.
	/// </summary>
	static TestScript {
		return "home=$1 tmp=$2; shift 2; " +
			"hex() { case \"$1\" in \"\"|*[!0-9a-f]*) return 1;; esac; [ ${#1} -eq 8 ] || [ ${#1} -eq 16 ]; }; " +
			"refuse() { echo \"soup-go: not a test directory of this build, refusing to clean it: $1\" >&2; exit 125; }; " +
			"h=${home\%/}; case \"$home\" in /*/t/*/) hex \"${h##*/t/}\" || refuse \"$home\";; *) refuse \"$home\";; esac; " +
			"if [ -n \"$tmp\" ]; then case \"$tmp\" in /*/sg*) hex \"${tmp##*/sg}\" || refuse \"$tmp\";; *) refuse \"$tmp\";; esac; fi; " +
			"clean() { chmod -R u+w \"$home\" 2>/dev/null; find \"$home\" -mindepth 1 -delete || return 1; " +
			"if [ -n \"$tmp\" ]; then [ -L \"$tmp\" ] || chmod -R u+w \"$tmp\" 2>/dev/null; rm -rf \"$tmp\" || return 1; fi; }; " +
			"clean || exit 125; " +
			"if [ -n \"$tmp\" ]; then mkdir -m 700 \"$tmp\" || exit 125; fi; " +
			"\"$@\"; status=$?; clean; exit $status"
	}

	SkipRun_(importPath) {
		for (pattern in _config["TestsSkipRun"]) {
			if (pattern == importPath) return true
			if (pattern.endsWith("/...")) {
				var prefix = pattern[0..-5]
				if (importPath == prefix || importPath.startsWith(prefix + "/")) return true
			}
		}

		return false
	}

	/// <summary>
	/// One operation creates every directory. Only the directories directly under the target
	/// are declared: Soup orders every operation writing below a declared directory after the
	/// operation that declares it, and an operation may not declare a directory inside another
	/// of its own.
	/// </summary>
	DirectoriesOperation_(directories) {
		var declared = []
		for (directory in directories) {
			var relative = directory[_target.bytes.count..-1]
			if (relative.indexOf("/") == relative.bytes.count - 1) declared.add(directory)
		}

		return GoOperation.new(
			"MakeDir [%(directories.count) directories]",
			GoPlanner.Environment,
			["mkdir", "-p"] + directories,
			_target,
			[],
			declared)
	}

	static TrimSeparator_(directory) {
		if (directory.endsWith("/") && directory.bytes.count > 1) return directory[0..-2]
		return directory
	}
}
