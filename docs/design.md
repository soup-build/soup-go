# soup-go design

Status: working design for the first implementation. Change this file when the design changes.

## Goal

`soup build` on a directory holding a `go.mod` and a `recipe.sml` with `Language: 'Go|0'` produces
the same binaries `go build ./...` would, plus (optionally) the test binaries `go test -c` would,
with every compile, assemble, link and test run expressed as its own Soup operation.

A recipe can also name packages that belong to no module (`Packages: ['std']`); such a recipe has
no `go.mod`. That is how the standard library is compiled once and shared (see Shared state).

Acceptance target: the `cambium` module at `/workspaces/repos/mils/code` (961 `go list` entries with
tests, 250 standard library packages, assembly, embeds, 92 test binaries).

## Principles

1. **Go owns loading, Soup owns execution.** `go list` is the only place module resolution, build
   constraints, embed resolution and test variant computation happen. The extension never
   re-implements them. Soup runs `compile`, `asm`, `link` and the tests itself.
2. **`go.mod` stays the source of truth.** The recipe adds only what Soup needs.
3. **No network, no user-level Go state.** `GOPROXY=off`, `GOENV=off`, `GOTOOLCHAIN=local`,
   `GOWORK=off`, and no `-mod` flag: `go.mod` is never changed (go's default, `-mod=readonly`),
   and a module with a `vendor` directory is built from it (go's default then, `-mod=vendor`). Go's cache is a scratch directory inside the target directory.
4. **Pure planner.** Turning the package list into operations is a pure Wren function with no
   `Soup.*` calls (`code/extension/planner/`), so it is unit tested without a toolchain.
5. **Match `go build` flags.** Where a flag choice exists, do what `go build -n` prints, unless this
   document records a deliberate divergence.
6. **Command lines are stable.** The same sources give byte-identical operations on every
   generate (sorted keys everywhere, no time stamps, no random names), because Soup finds an
   operation's previous result by its command line.

## Environment facts (verified)

- Go 1.27.5 at `/home/vscode/sdk/go1.27.5`. `pkg/tool/linux_amd64` has `asm cgo compile cover fix
  link preprofile vet`. There is **no `pack`** and no precompiled standard library.
- Patched Soup client: `/workspaces/repos/soup/out/run/bin/soup`. **Use this binary, not
  `/usr/bin/soup`.** The extension needs every one of these changes to the Soup core, all found
  while building it (see "Required Soup fixes" below).
- Soup operations cannot set environment variables, and the Linux monitor runs every child with
  `HOME=/ USER=user1 PATH=/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`. `/usr/bin/env` is the
  launcher when the environment has to change.
- **Every Go tool is started as `/usr/bin/env -u HOME -u XDG_CONFIG_HOME <tool> ...`.** `go`,
  `compile`, `asm` and `link` all open telemetry counters under `$HOME/.config`. With `HOME=/` that
  is a failed `mkdir /.config` on every tool start, recorded by Soup as an observed file that
  never exists (which, before the patched client dropped such files, made every Go operation out
  of date on every build). Without `HOME` the tools do not touch telemetry at all (checked with
  strace).
- Soup hands the extension the package and target directories as macros (`/(PACKAGE_name)/`,
  `/(TARGET_name)/`) that it resolves inside operation arguments. A declared input below the
  package directory must be written with the macro; the real path is rejected ("File access
  denied"). Real paths are fine for SDK directories (GOROOT, module cache).
- An operation is rerun when its command line was not run before, or its executable or an
  **observed** input or output is newer than the last run or missing. Declared inputs and outputs
  only order the graph and grant access.
- An operation may not declare a directory and a directory inside it as outputs (reported as a
  circular reference). In-process `WriteFile` (`./writefile.exe`) does not create parent
  directories.
- Preprocessor operations: stdout must be one SML document; it is handed to phase 2 as
  `globalState["Preprocessors"][i]["Result"]`. SML needs `,` or newline between table entries and
  list items; a trailing comma before `]` is a parse error (verified), so the template must
  emit separators only between items. Strings are single-quoted.
- The Go SDK is registered by hand in `~/.soup/local-user-config.sml` as SDK `Go` with properties
  `Version GoRoot GoExecutable ToolDirectory ModCache OS Arch` and read access to GOROOT and the
  module cache. `swhere` in the patched Soup tree finds the toolchain and writes this entry
  (`go-sdk-utilities.cs`, `DiscoverGoAsync`); `Arch` is `GOHOSTARCH`.
- A consumer needs a hand-written `package-lock.sml` (the package service does not know Go, so
  `soup restore` cannot produce one). See `samples/hello/package-lock.sml`.
- The extension's own `package-lock.sml` must list both `go` and `'soup|go'` in the Wren closure.
- Put the output root (`OutputRoot` of a `root-recipe.sml`) **outside the Go module directory**
  when you can. If it is inside, name it so the go command ignores it (a name starting with `.`
  or `_`), otherwise `./...` walks into it. `out/` at the root of this repository is outside
  every sample module.

## Recipe schema

```
Name: 'cambium'
Language: 'Go|0'
Version: 1.0.0
# go list patterns, relative to the package directory. Default ['./...'].
Packages: [ './...' ]
# Build tags. Default [].
Tags: [ ]
# Extra compile flags for the packages of the main module, after the defaults.
CompilerFlags: [ ]
# Extra link flags for every binary, after the defaults.
LinkerFlags: [ ]
# Import path of the main package `soup run` starts. Required only when there are several.
Run: 'cambium/client/cmd/cambium'
# File names for binaries, by import path. Default: the last element of the import path
# (the one before it when the last is a major version, v2 and up), or the whole flattened
# import path when two main packages would get the same name.
Executables: { 'cambium/tools/gen': 'cambium-gen' }
Tests: {
	# Build test binaries. Default false.
	Build: true
	# Run test binaries as operations. Default false. Needs Build.
	Run: true
	# Import paths (exact, or prefix ending in '/...') whose tests are built but not run.
	SkipRun: [ ]
	# Extra arguments for every test binary.
	Arguments: [ '-test.short' ]
	# Default '10m'.
	Timeout: '10m'
	# Where the temporary directories of test runs are made. Default '/tmp/'. '' puts them
	# below the target directory (see Test runs for what that breaks).
	TempDirectory: '/tmp/'
	# Extra environment variables for every test run.
	Environment: { NAME: 'value' }
}
```

Unsupported in this version, and an error when requested (`Cgo`, `Race`, `Coverage`, `TrimPath`
set to true, `PGO`, a `BuildMode` other than `exe`): cgo (`CGO_ENABLED` is always 0), race, build
modes other than `exe`, PGO, coverage, `-trimpath`. The keys are reserved so they can be added
without changing meaning.

Linux only. `Executables` values are plain file names: not empty, not `.` or `..`, no `/`, and not
starting with `-`.

**Architecture.** The target is the `-architecture` parameter (`x64` or `arm64`), by default the
machine's own: the `Arch` property of the Go SDK registration. Every Go tool operation gets
`GOOS`, `GOARCH` and the instruction set level `go build` uses by default (`GOAMD64=v1` or
`GOARM64=v8.0`) in its environment; the tools in `pkg/tool/<host>` compile for any target. When
the target is not the host, tests are built and not run, whatever `Tests.Run` says: the build
has one extra operation that does nothing and whose title says so (messages of a task are not
shown by `soup build`). Developed on amd64; the arm64 cross build of the samples is part of the
end to end checks (ELF machine of the binaries, target recorded in every archive). Running on an
arm64 host has not been tried.

The Debug flavor's `-N -l` and `CompilerFlags` apply to packages of the main module only; the
standard library and third-party modules are always compiled the way `go build` does.

## Tasks

| Task | Runs after | Job |
|---|---|---|
| `InitializeDefaultsTask` | - | `Build.{HostPlatform, System, Architecture, Flavor, GOOS, GOARCH, HostGOARCH}` from parameters. `x64`→`amd64`, `arm64`→`arm64`; the default and `HostGOARCH` come from `Arch` of the SDK `Go` in `globalState["SDKs"]`. |
| `ResolveToolsTask` | InitializeDefaults | Find SDK `Go` in `globalState["SDKs"]`. Fill `activeState["Go"]` with tool paths. |
| `RecipeBuildTask` | ResolveTools | Recipe → `activeState["Build"]`, with defaults and validation. |
| `BuildTask` | all | Phase 1: emit the `go list` preprocessor operation. Phase 2: parse, plan, create operations, publish shared state. |

## Phase 1: the loader operation

```
/usr/bin/env -u HOME -u XDG_CONFIG_HOME
  GOENV=off GOCACHE=<target>/gocache-list GOMODCACHE=<ModCache>
  GOFLAGS=-buildvcs=false GOPROXY=off GOTOOLCHAIN=local GOWORK=off CGO_ENABLED=0
  GOOS=<os> GOARCH=<arch> GOAMD64=v1|GOARM64=v8.0 SOUP_GO_FINGERPRINT=<n>:<checksum>
  /bin/sh -c <script> sh <target> <go> list -e -deps [-test] -f <template> -- <patterns...>
```

- `GOFLAGS` also carries `-tags=a,b` when the recipe has `Tags`.
- The script (`GoLoader.Script`) runs the go command, keeps its output in
  `<target>/packages.sml` and prints it only when it is a complete answer:
  - a back quote in the path of the package or target directory is refused before anything
    runs (the template carries both paths as Go raw strings, which a back quote would end);
  - `-e` makes the go command list a package it cannot load (unknown import, missing module,
    import cycle, no Go files) with its error instead of stopping at the first one. For those
    the template prints `{{.Error}}`, go's own message with position and import stack,
    between two marker lines; the script prints all of them to stderr and exits 1. They are
    the last thing the build prints before Soup's own "Operation exited" lines, with no Wren
    stack trace, and phase 2 never runs;
  - no package at all (`go build` only warns): an error. The script then asks the go command
    once more, with `CGO_ENABLED=1`, which of the named packages have cgo files, and prints
    `<package>: uses cgo, which soup-go does not support ...` for each. A package whose every
    file imports "C" does not exist with cgo off, which is how this extension always builds.
  Errors that are not about one package (syntax error in `go.mod`, `go` directive newer than
  the SDK) make `go list` itself exit non-zero, with go's message.

- Working directory: the package directory.
- `-test` only when `Tests.Build` is true.
- `-buildvcs=false`: otherwise the go command looks for `.git` and friends above the package
  directory, outside what the operation may read.
- `SOUP_GO_FINGERPRINT` is a count and FNV-1a checksum over **every file path** in
  `globalState["FileSystem"]`. Soup reruns an operation when its command or a file or directory
  it opened changes. That alone covers most changes: the go command lists the directories it
  walks, so a file or directory added to one of those is seen (verified by making the
  fingerprint a constant: new files, new nested directories and new embedded files were all
  still picked up). It does not cover what the go command only asks about without opening:
  `stat` is not traced. The case in the end to end checks: a recipe that builds `./cmd/app`
  only, in a module whose `vendor` directory is removed and put back. The go command checks
  `vendor/modules.txt` with `stat` and never lists the module directory; with a constant
  fingerprint the loader does not run and the binary is built from the wrong sources. With the
  set of paths in the command, any file added, removed or renamed below the package directory
  runs the loader again (well under a second).
  Everything the go command could read is included: hidden files and directories (an embed
  pattern can name them explicitly or through `all:`), `node_modules` (go has no rule about
  it), `testdata`, `vendor`. Left out is only what it never reads: `.git`, `.hg`, `.svn` and
  `.bzr` (embedding refuses them), `.soup`, and any directory below the package directory that
  holds a `.soup` directory, which is a Soup target directory when the output root lies inside
  the package. The package directory itself is never skipped.
- The template prints one SML entry per package, keyed by the `ImportPath` as `go list` prints it
  (test variants look like `p [q.test]`). The main package go synthesizes for a test binary,
  `p.test`, gets `#` appended to its key (see "What is linked"). Fields: `Root Target Dir Name
  Standard Module MainModule GoVersion ForTest GoFiles SFiles SysoFiles EmbedPatterns
  TestEmbedPatterns XTestEmbedPatterns EmbedFiles Imports ImportMap DefaultGODEBUG`, and `Deps`
  **only for
  entries that get linked** (`Name` is `main` and `ForTest` is empty; it is large, and for those
  it is authoritative because it includes linker-implied packages).
- Every file name and free text field goes through the template function `urlquery` and is
  decoded in Wren, so quotes, backslashes and newlines in paths or error messages cannot break
  the SML. (Import paths cannot contain such characters and are printed as they are.)
- `Root` and `Target` carry the two directory macros through the operation: Soup replaces them in
  the arguments with the real directories, the template prints those, and the decoder rewrites
  every `Dir` and file path that starts with one of them back to the macro. That is how phase 2
  gets paths it is allowed to declare.
- `go list -test` writes each generated test main into `GOCACHE` and reports its absolute path in
  `GoFiles`. See "Test mains" below for how it reaches the compiler.
## Phase 2: the planner

Input: the package table, the build configuration, and a map of external archives (see shared
state). Output: an ordered list of operations plus the tables for shared state.

Skipped entries: `unsafe`; anything in the external archive map; entries without Go files
(directories that only hold tests: their test variants are separate entries).

### Naming

`flat(key)`: the list key with `/` → `,` and a variant suffix ` [q.test]` → `@` + flat(q.test).
An import path cannot contain `,` or `@` (nor a space or `[`), so the mapping is injective. A
result longer than 200 bytes is cut and gets `@@` plus 16 hexadecimal digits: two 32 bit FNV-1a
hashes of the whole name with different start values. `@@` cannot appear in a name that was not
cut. (`+` and `~`, earlier choices for the two markers, are legal in import paths.)
`strip(key)` removes the variant suffix.

```
<target>/obj/<flat>.a                 package archive
<target>/obj/<flat>.importcfg
<target>/obj/<flat>.embedcfg          only with embeds
<target>/obj/<flat>.symabis           only with assembly
<target>/obj/<flat>.asm/              only with assembly: compile.a, go_asm.h, <file>.o
<target>/obj/<flat>.compile.a         only with .syso files and no assembly
<target>/obj/symabis-include/go_asm.h one empty file for every symabis step
<target>/obj/<flat>.link.importcfg    linked entries
<target>/bin/<name>                   main packages
<target>/test/<flat>                  test binaries
<target>/testmain/<flat>.go           copies of the generated test mains
<target>/t/<8 hex digits>/            HOME of a test run (FNV-1a of flat)
<target>/gocache-list/                scratch GOCACHE for go list
```

One operation, `/usr/bin/env mkdir -p <every directory, sorted>`, creates all directories. It
declares only the directories directly under the target as outputs (see Environment facts); Soup
orders every operation that writes below a declared directory after it.

Binary names: see `Executables` in the schema. Two binaries with the same final name are a
generation error naming both.

### What is linked

An entry is linked when `Name` is `main` and `ForTest` is empty: main packages go to `bin/`, the
synthesized `p.test` mains go to `test/`. Which of the two an entry is does not follow from its
import path: a directory may be named `tool.test`. The synthesized main is the one whose only
source file is an absolute path (into the loader's `GOCACHE`; a package's own files are listed
relative to its directory). The template marks it in the key, the decoder turns the mark into
the field `TestMain`, and a hand-written main package with the same import path as a
synthesized one (`x.test` next to the tests of `x`) is an error naming both. A main package recompiled for its own test
(`p [p.test]`) also has the name `main` but is a library there: it is compiled with
`-p <strip(key)>`, like `go test` does.

### Per package

Every Go tool below (`asm`, `compile`, `link`) is started as
`/usr/bin/env -u HOME -u XDG_CONFIG_HOME GOOS=<os> GOARCH=<arch> GOAMD64=v1|GOARM64=v8.0 <tool> ...`;
the commands are written without that prefix.

1. **importcfg** (in-process WriteFile operation). Sorted `importmap src=<strip(dst)>` lines for
   each `src → dst` in `ImportMap` where `strip(dst) != src`, then `packagefile
   <strip(I)>=<archive(I)>` for each entry `I` of `Imports` except `unsafe` and `C`. A linked
   entry also gets `packagefile runtime=...`, as `go build -n` shows.
2. **embedcfg** when the entry has embed patterns: JSON `{"Patterns": {pattern: [files]}, "Files":
   {file: absolute path}}`. Patterns come from `EmbedPatterns`, plus `TestEmbedPatterns` for an
   in-package test variant; the external test package (`p_test [p.test]`) takes
   `XTestEmbedPatterns` from the entry of `p` built for the same test. A file belongs to a
   pattern (after dropping an `all:` prefix) when the pattern glob-matches the file path or one of
   its parent directories, using Go `path.Match` rules; when a directory matched and the pattern
   has no `all:`, files with a path element below that directory starting with `.` or `_` are
   left out. `EmbedFiles` is the list to select from (`go list` has already expanded it).
3. **symabis** when `SFiles` is non-empty:
   `asm -p <pkgpath> -trimpath "<obj>=>" -I <obj>/symabis-include/ -I <GOROOT>/pkg/include
   -D GOOS_<os> -D GOARCH_<arch> [-std] [-D GOAMD64_v1 on amd64] -gensymabis -o <flat>.symabis <files.s>`.
4. **compile**: `compile -o <archive> -trimpath "<obj>=>" -p <pkgpath> -lang=go1.N [-std]
   [-complete] -goversion go<version> [-symabis ...] -c=4 [-N -l] [CompilerFlags] -nolocalimports
   -importcfg <cfg> [-embedcfg <cfg>] -pack [-asmhdr ...] <files>`.
   - `pkgpath` is `main` for linked entries, otherwise `strip(key)`.
   - `-lang` from the module's `go` directive, major.minor only; `go1.16` when the module has
     none; the SDK's own version for the standard library, which also gets `-std`.
   - `-complete` when there are no assembly and no `.syso` files, except for the standard library
     packages cmd/go exempts (`bytes internal/poll net os runtime/metrics runtime/pprof
     runtime/trace sync syscall time`).
   - Working directory is the package `Dir`; source files are passed as `./name`, except
     absolute ones (the copied test main).
   - Declared inputs: sources, embed files, importcfg, embedcfg, symabis, the archive of every
     direct import.
5. **asm**, one operation per `.s` file (same flags as symabis without `-gensymabis`, `-I` on the
   package's `.asm/` directory where the compiler wrote `go_asm.h`), then **pack**.
   Soup forbids two operations declaring the same output, so for packages with assembly or
   `.syso` files the compiler writes `compile.a` and the pack step produces `<flat>.a` as a copy
   of it with the objects appended.

   **pack is a `/bin/sh` script** (`GoPlanner.PackScript`, the only copy). The Go distribution
   ships no pack tool, and building one inside the build (`go build cmd/pack`) costs seconds per
   recipe and a second Go cache. Appending to an archive is small: per object a 60 byte
   header (name cut to 16 bytes, time 0, owner 0, group 0, mode 644, size) and the bytes, padded
   with one zero byte to an even length. `scripts/e2e.sh` checks the result is byte-identical to
   what `go tool pack r` writes, for `runtime` and a sample package. Known differences: pack
   records the mode of the object file where the script always writes 644 (what a file created
   under the default umask has), and pack cuts a long name at a character boundary where the
   script cuts at 16 bytes (same for ASCII names; the linker does not use the names).
   **Linux only**: a Windows port needs a real tool for this step.

Every flag list was checked against `go build -a -n` and `go test -c -a -n` output for
`samples/multi` (219 distinct compile, asm and link commands, standard library included): after
normalizing paths the two sets are equal except for the divergences listed below.

### Test mains

`go list -test` regenerates `<GOCACHE>/.../<hash>-d` files for the test mains whenever it runs,
with a new time stamp and the same content. Compiling them in place would recompile and relink
every test binary each time the loader reruns. So each one is copied by its own operation,
`/bin/sh -c 'cmp -s "$1" "$2" || cp "$1" "$2"'`, to `<target>/testmain/<flat>.go`; the copy only
changes when the content does, and the compiler reads the copy (with an extra `-trimpath` rule
that names it `_testmain.go`, as `go test` does).

### Per linked entry

```
/usr/bin/env -u HOME -u XDG_CONFIG_HOME GOOS=... GOARCH=... GOAMD64=...|GOARM64=...
  GOROOT=<GoRoot> link -o <out>
  -importcfg <flat>.link.importcfg [-X=runtime.godebugDefault=<DefaultGODEBUG>] -buildmode=exe
  [-X testing.testBinary=1] [LinkerFlags] <archive>
```

The link importcfg has `packagefile <strip(key)>=<archive>` for the entry itself, then
`packagefile <strip(D)>=<archive(D)>` for every `D` in `Deps`, variants included (a test binary
links `p [p.test]` under the name `p`). `-X testing.testBinary=1` only for test binaries.
`DefaultGODEBUG` comes from `go list` (it depends on the module's `go` directive and `//go:debug`
lines); the flag is left out when it is empty, as cmd/go does. Declared inputs: every archive.

### Test runs

When `Tests.Run` is true, for each test binary not matched by `SkipRun`:

```
/usr/bin/env PWD=<Dir> PATH=<GoRoot>/bin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
  TMPDIR=<Tests.TempDirectory>sg<hash> HOME=<target>/t/<hash>/
  GOMODCACHE=<ModCache> GOPROXY=off [Tests.Environment, sorted]
  /bin/sh -c <script> sh <target>/t/<hash>/ <Tests.TempDirectory>sg<hash>
  <target>/test/<flat> -test.paniconexit0 -test.timeout=<Timeout> [Arguments]
```

The script (`GoPlanner.TestScript`) is the launcher of every test run:

1. It checks the two directories it was given have the shape the planner gives them
   (`/…/t/<8 or 16 hex>/` and `/…/sg<8 or 16 hex>`) and refuses anything else, exit status 125.
   They are arguments, not `$HOME` and `$TMPDIR`: nothing in the environment can point the
   clean-up at another directory.
2. It empties the `HOME` directory and removes the temporary directory, after `chmod -R u+w`
   (Go tests leave read-only trees such as module caches, which `rm -rf` alone cannot remove),
   and makes the temporary directory again with mode 700. `mkdir` without `-p`: when the name
   is taken by something it could not remove (another user's directory or link in a sticky
   `/tmp`), the operation fails instead of running the test where somebody else is in control.
3. It runs the test as a child, cleans both directories the same way again, and exits with the
   status of the test (128 + n when signal n ended it).

So every run starts with an empty `HOME` and `TMPDIR` whatever the previous run did, a killed
run is cleaned up by the next one, and nothing is left in `/tmp` between builds. The price:
what a failing test wrote there is gone when the build stops.

Only when the target architecture is the host's (see Architecture). Working directory: the
package `Dir`, as `go test` does. Soup shows what a test binary prints
(nothing for a passing test unless it logs to stderr; the failures of a failing one). The first failing test fails the build and stops it, so later tests do not run (`go test`
runs every package and reports all failures). A passing test is not rerun until the binary or a
file it read changes. There is no `go vet` step (`go test` runs a subset of vet first).

- **`HOME`** is a directory of the test's own, `<target>/t/<8 hex digits>/` (the FNV-1a
  hash of the flat name; two test binaries of one build with the same eight digits both get
  sixteen, so a name depends on the import path and never on the order of planning), emptied
  by the launcher before and after every run. It is short and has no commas, unlike
  the flat name: tests put the paths they are given into unix socket addresses and into comma
  separated option strings (mount options). Which package a directory belongs to is in the
  operation's command line.
- **`TMPDIR`** is `/tmp/sg<8 hex digits>` by default, a directory of the test's own in the
  place `go test` uses. The digits are the FNV-1a hash of the **real path** of the target
  directory and the flat name, so every flavor, architecture, checkout and user has its own
  (the loader prints the real path; phase 2 only knows the macro otherwise). It exists only
  while the test runs. Byte budget: a unix socket path holds 107 bytes; `/tmp/sg<8 hex>` uses 15 (23 in the
  collision case), leaving 92 for what the test appends (`t.TempDir()` adds
  `/<test name>/<counter>/` before the socket's own name). The name is kept
  short because every byte counts against the socket path limit below. `Tests.TempDirectory` names
  another base directory. The first version put it below the target directory, and cambium's
  tests showed why that does not work: a unix socket path is limited to 107 bytes and a socket
  below `t.TempDir()` (up to 80 bytes of test name and counter) does not fit behind a target
  directory path; and tests that check a directory is private reject ancestors that other
  users can write to, which an output root usually has and a root-owned sticky `/tmp` does not.
  Soup's Linux monitor records accesses but does not block them, so writing below `/tmp`
  works. Using `/tmp/` itself does not: a test opens its `TMPDIR` when it removes its temporary
  files, the directory becomes an observed input, and `/tmp` changes whenever anybody creates a
  file there, so the test would run again on almost every build.
  `Tests.TempDirectory: ''` gives the test its `HOME` directory as `TMPDIR` instead.
- `GOMODCACHE` points at the SDK's module cache and `GOPROXY=off`, so a test that runs the go
  command finds the modules of the build and does not use the network (the default module cache
  would be below the empty `HOME`).
- `Tests.Environment` comes last and overrides these, with three exceptions that are an error
  in the recipe: `HOME` and `TMPDIR` (the launcher removes what is in them; the directories are
  the build's to choose) and `PWD` (it has to name the working directory). `PATH` may be set:
  a test suite that needs tools from elsewhere has no other way to get them, and it then
  replaces the default, the go command included. `GOMODCACHE` and `GOPROXY` may be set too; a
  recipe that sets `GOPROXY` has chosen to let its tests use the network.

## Shared state

```
Language: 'Go'
Build: {
	Config: '<goos>/<goarch>/go<version>/<GoRoot>/<sorted tags>'
	RunExecutable: '<bin path>'
	RunArguments: []
	Executables: { '<import path>': '<bin path>' }
	TestExecutables: { '<import path>': '<test path>' }
	# Only standard library packages, non-variant.
	StandardArchives: { '<import path>': '<archive path>' }
}
```

A Go recipe that lists another Go recipe under `Dependencies.Runtime` merges that recipe's
`StandardArchives` into the planner's external archive map, after checking `Config` is identical
(a different configuration is an error). This lets one `go-std` recipe (`Packages: ['std']`, no
`go.mod`, see `samples/std`) compile the standard library once for every consumer
(`samples/hello-shared-std` compiles one package). Only standard library archives are shared:
third-party and local module packages are always compiled by the consuming recipe, because Go
selects one version of every module from the main module's graph and an archive built under a
different selection fails the linker's fingerprint check. Standard library test variants
(`p [q.test]`) are never shared either.

## Required Soup fixes

The released Soup client cannot build Go with this extension. The patched client has:

1. `Go` as a known language (`Language: 'Go|0'` resolves to the `soup|go` extension).
2. Monitor: a child that prints more than a pipe buffer no longer deadlocks.
3. Generator: building the operation graph no longer takes exponential time on deep dependency
   chains (the standard library has them).
4. Monitor: a race in the process table ("Missing process trace state") that failed random
   operations of every Go build.
5. File system state: the root of a preloaded directory tree gets its write time. Without it the
   package directory itself, which `go list` opens, was always "missing" and the loader ran on
   every build.
6. Build runner: the write time of `generate-input.bvt` and of the operation result files is
   re-read after Soup rewrites them. Without it a changed generate input (a new source file) only
   took effect one build late, and removing a file failed the next build.
7. Evaluate engine: an in-process `WriteFile` closes the file before taking the evaluate time.
   Without it a file could be newer than the operation that wrote it, and a few of a thousand
   importcfg files were rewritten on the next build, with everything downstream of them.
8. Monitor: `unlinkat` is traced, paths relative to a directory handle are resolved through
   `/proc/<tid>/fd/<n>` (`openat`, `mkdirat`, `renameat`, `unlinkat`), and failed creates,
   renames and removals are not recorded. Go removes files with `unlinkat` on directory handles,
   so before this every temporary file stayed in the observed sets as a missing file.
9. Monitor: the string reader returned short strings at unaligned addresses with trailing NUL
   bytes (`unlinkat(fd, "001")`), so such a path never matched the one recorded at creation.
10. Monitor: the executable of every `exec` is an observed input. Without it a relinked test
    binary did not rerun its test (the operation's own executable is `/usr/bin/env`).
11. Monitor: `/dev/`, `/sys/` and `/proc/` are ignored, as are executables deleted while running,
    and a removal matches the recorded path with or without a trailing `/` (`mkdir "x/"`, then
    `rmdir "x"`).
12. Build runner: operation results are saved as soon as a regenerated graph is loaded and when
    a build ends with an exception. Without it a build that failed after the graph changed
    could be followed by one that reported success without running the failed operation
    (verified: a test that kills itself with `SIGTRAP`, then rewritten to fail, fails the build
    both times and every time after).
13. Monitor: a real `SIGTRAP` is delivered to the tracee; `exec` from a program with several
    threads resets the syscall state and drops the former thread; exited tasks leave the process
    table (a build no longer ends with "Could be seen if the process is gone"); `openat2` flags
    are read from `struct open_how`.
14. Monitor: an operation ended by a signal reports 128 + the signal number instead of 0, and
    a tracee that disappears between a stop and the monitor's next request (`ESRCH`) is
    treated as gone, not as a failure of the build.
15. Monitor: an open for writing that failed is not recorded as an output; paths relative to
    a directory handle are also resolved for `openat2`, `renameat2` and `linkat`; relative
    paths are resolved against the working directory of the tracee itself (`/proc/<tid>/cwd`),
    so `t.Chdir` and `cmd.Dir` in tests are followed (verified: a test that reads `data.txt`
    after `t.Chdir` and starts `cat` with a relative `cmd.Dir` reruns when either file
    changes).
16. Build runner: results older than the graph they belong to are discarded when they are
    loaded ("Previous build was interrupted, discarding phaseN results"). Without it a build
    killed between writing a new graph and saving its results could be followed by one that
    reported success without running a failing test (verified with the build killed on the
    close of `generate-phase2.bog`: the next build rebuilds everything and fails on the test).
17. Monitor: a failed `execve`/`execveat` no longer ends the build; processes an operation
    leaves behind are killed when its main process exits (see the gap below).
18. `swhere` finds a Go toolchain and writes the SDK registration (`go-sdk-utilities.cs`).

## Soup core: known gaps affecting test-run caching

Compile, assemble, pack and link operations are cached exactly: a build with nothing changed
runs none of them. Test runs are cached by what the monitor observed, and real test suites do
things the monitor does not model yet. On cambium (92 test packages, 91 run) a build with nothing
changed still runs 9 test operations, about a minute instead of a second. The causes, from
`soup build -v:d`, each make a test run again that did not have to. The opposite error exists
too, and it is the one that matters for correctness:

- **`stat` is not traced.** The monitor records opens, not `stat` or `access`. A test whose
  result depends on whether a file exists, or on its size or time, without opening it, is not
  run again when that file changes or disappears; `go test` would run it again (its test log
  records `stat` calls). The same gap is why the loader needs its fingerprint. Workaround:
  touch a file the test does open, or run the test binary from `<target>/test/` by hand.

- **Observed paths that are gone afterwards** (3 operations). Any path an operation touched
  that no longer exists when the next build starts is reported as `File Missing` and reruns the
  operation. The monitor drops files it sees deleted, and the test launcher deletes the whole
  temporary directory inside the operation, but a file below a directory that was renamed
  stays recorded under the old name and is never seen deleted there
  (`/tmp/sg…/001/cambium/podman-machine-retired.partial/devcontainer-operations`,
  `…/operations/history/<id>.json`, `…/002/Containerfile`).
  A general rule, dropping observed paths that do not exist when the result is stored, was
  tried in the engine and withdrawn because the engine's unit tests rely on the current
  behaviour. (Earlier causes are gone with the fixes above: lookups by `git` above the
  package, a directory created and removed inside the package, an argument taken for a path.)
- **Shared directories as inputs.** A test that opens `/tmp` itself (not its `TMPDIR`) has
  `/tmp` as an observed input and reruns whenever anything creates or removes an entry there
  (`File altered after last evaluate [/tmp]`, 6 cambium test packages). Every test run does
  that: its launcher makes and removes `/tmp/sg<hex>`. So these six run again whenever any
  test ran in the build before, and the three above see to that.
- **`SIGSTOP` is not honoured.** A test that sends `SIGSTOP` to a child and expects it to stay
  stopped fails under the ptrace monitor (`cambium/steward/app`,
  `TestDelegatedDrainReportsWhenItStopsWaiting`): the monitor resumes the tracee. That test
  passes outside Soup with the same environment.
- **Processes a test leaves behind are killed** when the test operation ends; under `go test`
  a daemon started by a test lives on. On the patched client of this writing the kill does not
  complete for a daemon that detached itself (double fork, `setsid`): the process is left in
  a ptrace stop with `SIGKILL` pending, the monitor waits for it, and the build hangs after
  its last operation (reproduced twice with a test that starts such a daemon).
- **Declared inputs are not checked.** The out-of-date check uses the executable and the
  observed inputs only. Checking declared inputs as well would not depend on the monitor seeing
  every access (fix 10 above was such a case).
- **No blocking.** The Linux monitor records accesses and does not block them: this is tracking,
  not a sandbox. A test, or any tool, can read and write anywhere the user can. A file it leaves
  outside the target directory silently becomes an observed output.
- **An interrupted build can cost a full rebuild.** Results are saved when a regenerated graph
  is loaded and when the build ends. A build killed before the first save leaves results older
  than its graph; the next build discards them and runs every operation again (correct, and
  slow). A build interrupted later keeps what was saved at the load and loses the operations
  it finished after that (measured after `SIGINT`: 86 of 86 compiles ran again).
- **Stale outputs are never removed.** Deleting `cmd/b` leaves `bin/b` in the target
  directory, and a renamed package leaves its old archive and test binary. Nothing uses them,
  but a script that globs `bin/` or `test/` finds them.
- **Build state is not relocatable.** A target directory copied to another path together with
  its sources is accepted as up to date, although the recorded paths point at the old place.
  This matters for restoring a CI cache into a different checkout path.
- **`-architecture x64` and no parameter are different builds** on an x64 machine: the
  parameters are part of the target directory name, so the explicit form gets its own
  directory and builds everything again.
- **Load.** Test operations run in parallel with compiles, under ptrace. A timing-sensitive
  test failed once in a clean cambium build (`server/portalapi`,
  `TestTerminalCreditNeverFollowsExit`) and passed when the build was run again.
- **Nothing between "all" and "first failure".** The build stops at the first failing operation;
  there is no way to run the remaining tests and report them all.
- Soup prints two warning lines for every operation that reads and writes the same file
  ("observed as both input and output"), which is every Go tool operation.

## Deliberate divergences from `go build`

- cgo is always off, and the build behaves exactly like `CGO_ENABLED=0 go build`: files that
  import "C" or need the `cgo` build tag are left out without a message, their `!cgo`
  counterparts are compiled. That is deliberate: packages written to work both ways rely on it
  (the standard library does, and so do third-party modules). What a build with cgo would have
  compiled is therefore not compiled here. Only when nothing is left - the patterns match no
  package - does the build fail, naming the packages that have cgo files.
- No build ID (`-buildid`), so binaries are not byte-identical to `go build`'s.
- No embedded module or VCS information: `runtime/debug.ReadBuildInfo()` returns `ok == false`,
  and `go version -m <binary>` shows no modules.
- The linker does not get `-extld=gcc` (only used with cgo).
- `-c=4` for the compiler; `go build` passes a number that depends on the machine and on how many
  packages it compiles at once. Soup runs many compiles in parallel already.
- `-trimpath` only rewrites the object directory, as `go build` does by default. The value differs
  from go's (`$WORK/b001=>`) but has the same effect.
- Debug flavor disables optimization and inlining for main-module packages. Release matches
  `go build`.
- Tests are build outputs; test runs are operations cached by observed inputs, not by content
  hash. The first failure stops the build. No vet. `go test` in run mode also links with `-s -w`
  and passes `-test.testlogfile`; here the binaries are what `go test -c` produces.
- The generated test main is compiled under the name `<flat>.go` in `testmain/` instead of
  `_testmain.go` in a work directory (the name recorded in the binary is `_testmain.go` in both).
- **No early cutoff.** When a package is recompiled, everything that imports it is recompiled
  and relinked, even if its export data came out the same (a comment or a function body
  changed). `go build` hashes the export data and stops there.
- **Narrowing `Packages` and widening it again rebuilds.** The operations of packages that left
  the build are dropped from Soup's graph together with their history; when they come back
  they run again. go's cache keeps them.
- **The first failing test stops the build**; `go test` runs every package and reports all
  failures.
- Tests are not run in a cross build (go can, with `-exec` or binfmt emulation).
- The instruction set level is fixed at go's default (`GOAMD64=v1`, `GOARM64=v8.0`); the
  environment of the user does not change it.
- Toolchain switching is disabled. A `go` directive newer than the SDK is an error from `go list`.
- Go telemetry is off for every tool (no `HOME`).

## Open items

- Environment variables on operations in the Soup core (removes `/usr/bin/env`, needed on Windows).
- A pack tool for Windows (see pack above).
- Third-party modules as shared Soup packages (needs restore-time recipe synthesis and a relaxed
  package name grammar).
- cgo, race, coverage, build modes, `-trimpath`, module information in binaries.
- Running all tests and reporting every failure instead of stopping at the first.
- Soup core: a short, private scratch directory per operation (for example `/tmp/soup-<id>/`,
  mode 700, removed afterwards) would give tests an isolated `TMPDIR` without the path length
  and ownership problems of a directory below the target.
- Soup core: the out-of-date check looks at the operation's executable and at observed inputs
  only. Using declared inputs as well would not depend on the monitor seeing every access.
