# soup-go design

Status: working design for the first implementation. Change this file when the design changes.

## Goal

`soup build` on a directory holding a `go.mod` and a `recipe.sml` with `Language: 'Go|0'` produces
the same binaries `go build ./...` would, plus (optionally) the test binaries `go test -c` would,
with every compile, assemble, link and test run expressed as its own Soup operation.

Acceptance target: the `cambium` module at `/workspaces/repos/mils/code` (about 1400 Go files,
490 non-standard packages, 250 standard library packages, assembly, embeds, 97 test packages).

## Principles

1. **Go owns loading, Soup owns execution.** `go list` is the only place module resolution, build
   constraints, embed resolution and test variant computation happen. The extension never
   re-implements them. Soup runs `compile`, `asm`, `link` and the tests itself.
2. **`go.mod` stays the source of truth.** The recipe adds only what Soup needs.
3. **No network, no user-level Go state.** `GOPROXY=off`, `GOENV=off`, `GOFLAGS=-mod=readonly`,
   `GOTOOLCHAIN=local`, `GOWORK=off`. Go's cache is a scratch directory inside the target directory.
4. **Pure planner.** Turning the package list into operations is a pure Wren function with no
   `Soup.*` calls, so it is unit tested without a toolchain.
5. **Match `go build` flags.** Where a flag choice exists, do what `go build -n` prints, unless this
   document records a deliberate divergence.

## Environment facts (verified)

- Go 1.27.5 at `/home/vscode/sdk/go1.27.5`. `pkg/tool/linux_amd64` has `asm cgo compile cover fix
  link preprofile vet`. There is **no `pack`** and no precompiled standard library.
- Patched Soup client: `/workspaces/repos/soup/out/run/bin/soup` (adds the `Go` known language and
  a Linux monitor fix so a child that prints more than a pipe buffer no longer deadlocks).
  **Use this binary, not `/usr/bin/soup`.**
- Soup operations cannot set environment variables, and the Linux monitor runs every child with
  `HOME=/ USER=user1 PATH=/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`. `/usr/bin/env K=V ... exe`
  is the launcher when a variable is needed.
- Preprocessor operations: stdout must be one SML document; it is handed to phase 2 as
  `globalState["Preprocessors"][i]["Result"]`. SML needs `,` or newline between table entries and
  list items; a trailing comma before `]` is a parse error (verified), so the template must
  emit separators only between items. Strings are single-quoted.
- The Go SDK is registered by hand in `~/.soup/local-user-config.sml` as SDK `Go` with properties
  `Version GoRoot GoExecutable ToolDirectory ModCache OS Arch` and read access to GOROOT and the
  module cache. (`swhere` support is a separate work item.)
- A consumer needs a hand-written `package-lock.sml` (the package service does not know Go, so
  `soup restore` cannot produce one). See `samples/hello/package-lock.sml`.
- The extension's own `package-lock.sml` must list both `go` and `'soup|go'` in the Wren closure.

## Recipe schema

```
Name: 'cambium'
Language: 'Go|0'
Version: 1.0.0
# go list patterns, relative to the package directory. Default ['./...'].
Packages: [ './...' ]
# Build tags. Default [].
Tags: [ ]
# Extra flags, appended after the defaults.
CompilerFlags: [ ]
LinkerFlags: [ ]
# Import path of the main package `soup run` starts. Required only when there are several.
Run: 'cambium/client/cmd/cambium'
Tests: {
	# Build test binaries. Default false.
	Build: true
	# Run test binaries as operations. Default false.
	Run: true
	# Import paths (exact, or prefix ending in '/...') whose tests are built but not run.
	SkipRun: [ ]
	# Extra arguments for every test binary.
	Arguments: [ '-test.short' ]
	# Default '10m'.
	Timeout: '10m'
}
```

Unsupported in this version, and an error when requested: cgo (`CGO_ENABLED` is always 0), race,
build modes other than `exe`, PGO, coverage.

## Tasks

| Task | Runs after | Job |
|---|---|---|
| `InitializeDefaultsTask` | - | `Build.{HostPlatform, System, Architecture, Flavor, GOOS, GOARCH}` from parameters. `x64`→`amd64`, `arm64`→`arm64`. |
| `ResolveToolsTask` | InitializeDefaults | Find SDK `Go` in `globalState["SDKs"]`. Fill `activeState["Go"]` with tool paths. Host tool directory is `GoRoot/pkg/tool/<hostos>_<hostarch>/`. |
| `RecipeBuildTask` | ResolveTools | Recipe → `activeState["Build"]`, with defaults and validation. |
| `BuildTask` | all | Phase 1: emit the `go list` preprocessor operation. Phase 2: parse, plan, create operations, publish shared state. |

## Phase 1: the loader operation

```
/usr/bin/env GOENV=off GOCACHE=<target>/gocache GOMODCACHE=<ModCache> GOFLAGS=-mod=readonly
  GOPROXY=off GOTOOLCHAIN=local GOWORK=off CGO_ENABLED=0 GOOS=<os> GOARCH=<arch>
  SOUP_GO_FINGERPRINT=<n>:<checksum>
  <go> list -deps [-test] [-tags a,b] -f <template> <patterns...>
```

- Working directory: the package directory.
- `-test` only when `Tests.Build` is true.
- `SOUP_GO_FINGERPRINT` is a count and checksum over the names of every `.go`, `.s`, `go.mod`,
  `go.sum` path in `globalState["FileSystem"]`. Soup reruns an operation when its command or an
  observed input changes; a newly added file changes neither, so the fingerprint makes the command
  change. (`testdata`, hidden directories and the output directory are skipped.)
- The template prints one SML entry per package, keyed by the `ImportPath` as `go list` prints it
  (test variants look like `p [q.test]`). Fields: `Dir Name Standard Main ForTest GoVersion GoFiles
  SFiles HFiles EmbedPatterns TestEmbedPatterns XTestEmbedPatterns EmbedFiles Imports ImportMap
  Incomplete Error`, and `Deps` **only when `Name` is `main`** (it is large; the planner computes
  closures itself where it needs them, but for main packages `Deps` is authoritative because it
  includes linker-implied packages).
- `go list -test` writes each generated test main into `GOCACHE` and reports its absolute path in
  `GoFiles`. That file is a normal input to its compile operation.
- Any package with a non-empty `Error`, or `CgoFiles`, fails generation with a message naming it.
- A missing module shows up as an error from `go list`; the message tells the user to run
  `go mod download`.

## Phase 2: the planner

Input: the package table, the build configuration, and a map of external archives (see shared
state). Output: an ordered list of operations plus the tables for shared state.

### Naming

`flat(key)`: the list key with `/` → `+`, and a variant suffix ` [q.test]` → `@` + flat(q.test).
Neither `+` nor `@` can appear in an import path, so the mapping is injective.

```
<target>/obj/<flat>.a              package archive
<target>/obj/<flat>.importcfg
<target>/obj/<flat>.embedcfg       only with embeds
<target>/obj/<flat>.asm/           only with assembly: symabis/go_asm.h (empty), symabis/symabis,
                                   go_asm.h, <file>.o
<target>/bin/<name>                main packages; name is the last path element
<target>/test/<flat>.test          test binaries
<target>/test-tmp/<flat>/          TMPDIR and HOME for a test run
<target>/tools/pack                pack tool built from GOROOT
<target>/gocache/                  scratch for go list and the pack bootstrap
```

Two main packages with the same last element are a generation error naming both.

### Per package

Skip `unsafe`. If the key is in the external archive map, emit nothing and use that archive.

1. **importcfg** (in-process WriteFile operation). For each entry `I` of `Imports` except `unsafe`
   and `C`: `packagefile <strip(I)>=<archive(I)>`. For each `src → dst` in `ImportMap` where
   `strip(dst) != src`: `importmap src=<strip(dst)>`. `strip` removes the ` [q.test]` suffix.
2. **embedcfg** when `EmbedFiles` is non-empty: JSON `{"Patterns": {pattern: [files]}, "Files":
   {file: absolute path}}`. Patterns come from `EmbedPatterns` (plus `TestEmbedPatterns` for an
   in-package test variant, `XTestEmbedPatterns` for the external test package). A file belongs to a
   pattern (after dropping an `all:` prefix) when the pattern glob-matches the file path or one of
   its parent directories, using Go `path.Match` rules (`*` does not cross `/`).
3. **symabis** when `SFiles` is non-empty: write an empty `symabis/go_asm.h`, then
   `asm -p <pkgpath> -I symabis/ -I <GOROOT>/pkg/include -D GOOS_<os> -D GOARCH_<arch>
   [-D GOAMD64_v1] -gensymabis -o symabis/symabis <files.s>`.
4. **compile**: `compile -o <archive> -trimpath "<objdir>=>" -p <pkgpath> [-lang=go1.N] [-std]
   [-complete] [-symabis ...] [-asmhdr ...] -importcfg <cfg> [-embedcfg <cfg>] -pack -c=4
   [flavor flags] [CompilerFlags] <files>`.
   - `pkgpath` is `main` when `Name` is `main`, otherwise `strip(key)`.
   - `-lang` from `GoVersion`, major.minor only. None for the standard library.
   - `-complete` when there is no assembly, with the same standard library exceptions cmd/go has.
   - Working directory is the package `Dir`; source files are passed relative to it, except
     absolute ones (the generated test main).
   - Declared inputs: sources, embed files, importcfg, embedcfg, the archive of every direct import.
   - Flavor `Debug` adds `-N -l` for packages of the main module only. `Release` adds nothing.
5. **asm** one operation per `.s` file, then **pack** `pack r <archive> <objects...>`.
   Soup forbids two operations declaring the same output, so compile writes `<flat>.compile.a` for
   assembly packages and a combine step produces `<flat>.a` (copy then `pack r`, or the builder's
   equivalent; the final archive must be the declared output of exactly one operation).

Every flag list must be checked against `go build -n` output for the same package before it is
considered done. Record any deliberate difference in the divergence list below.

### Per main package

`link -o <out> -importcfg <flat>.link.importcfg -buildmode=<as go build -n> [LinkerFlags] <archive>`.
The link importcfg has `packagefile <strip(D)>=<archive(D)>` for every `D` in `Deps`, variants
included (a test binary links `p [p.test]` under the name `p`). Declared inputs: every archive.

Regular main packages (not `*.test`) go to `bin/`; test mains go to `test/`.

### Test runs

When `Tests.Run` is true, for each test binary not matched by `SkipRun`:

```
/usr/bin/env TMPDIR=<target>/test-tmp/<flat>/ HOME=<target>/test-tmp/<flat>/
  <target>/test/<flat>.test -test.timeout=<Timeout> [Arguments]
```

Working directory: the package `Dir`, as `go test` does. A failing test fails the build. A passing
test is not rerun until the binary or a file it read changes.

### pack bootstrap

One operation builds the pack tool from GOROOT source with the Go command, using the scratch cache:
`/usr/bin/env GOENV=off GOCACHE=<target>/gocache ... <go> build -o <target>/tools/pack cmd/pack`.
It is only emitted when some planned package has assembly.

## Shared state

```
Language: 'Go'
Version: '1.0.0'
Build: {
	Config: '<goos>/<goarch>/<go version>/<tags>'
	RunExecutable: '<bin path>'
	RunArguments: []
	Executables: { '<import path>': '<bin path>' }
	TestExecutables: { '<import path>': '<test path>' }
	# Only standard library packages, non-variant.
	StandardArchives: { '<import path>': '<archive path>' }
}
```

A Go recipe that lists another Go recipe under `Dependencies.Runtime` merges that recipe's
`StandardArchives` into the planner's external archive map, after checking `Config` is identical.
This lets one `go-std` recipe (`Packages: ['std']`) compile the standard library once for every
consumer. Only standard library archives are shared: third-party and local module packages are
always compiled by the consuming recipe, because Go selects one version of every module from the
main module's graph and an archive built under a different selection fails the linker's fingerprint
check.

## Deliberate divergences from `go build`

- cgo is always off.
- No build ID, no embedded module or VCS information.
- `-trimpath` only rewrites the object directory, as `go build` does by default.
- Debug flavor disables optimization for main-module packages.
- Tests are build outputs; test runs are operations cached by observed inputs, not by content hash.
- Toolchain switching is disabled. A `go` directive newer than the SDK is an error from `go list`.

## Open items

- `swhere` Go discovery.
- Environment variables on operations in the Soup core (removes `/usr/bin/env`, needed on Windows).
- Third-party modules as shared Soup packages (needs restore-time recipe synthesis and a relaxed
  package name grammar).
- cgo, race, coverage, build modes.
