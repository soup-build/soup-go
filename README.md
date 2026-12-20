# soup-go

A [Soup](https://github.com/SoupBuild/Soup) language extension that builds Go modules.

`go list` decides what has to be built; Soup runs every compile, assemble, link and test as its own
operation, so Go code gets Soup's incremental builds, file access tracking and dependency graph. The design,
with every place it differs from `go build`, is in [docs/design.md](docs/design.md).

## Prerequisites

- Linux. Developed and tested on amd64, with cross builds to arm64 (`-architecture arm64`).
  An arm64 host is supported by the code and has not been tried.
- A Soup client with the `Go` language and the fixes listed under "Required Soup fixes" in
  [docs/design.md](docs/design.md#required-soup-fixes). Today that is the patched client built
  from the `soup` repository next to this one (`/workspaces/repos/soup/out/run/bin/soup`); the
  released `soup` does not work.
- A Go toolchain (developed against 1.27.5). It does not need to be on the `PATH`.
- Every module the build needs is already in the module cache. The build never uses the network:
  run `go mod download` yourself first.

## Register the Go SDK

`swhere` from the patched Soup tree finds a Go toolchain and registers it. By hand: add the
toolchain to the `SDKs` list in `~/.soup/local-user-config.sml`:

```
{
	Name: 'Go'
	SourceDirectories: [
		'/home/me/sdk/go1.27.5/'
		'/home/me/go/pkg/mod/'
	]
	Properties: {
		Version: '1.27.5'
		GoRoot: '/home/me/sdk/go1.27.5/'
		GoExecutable: '/home/me/sdk/go1.27.5/bin/go'
		ToolDirectory: '/home/me/sdk/go1.27.5/pkg/tool/linux_amd64/'
		ModCache: '/home/me/go/pkg/mod/'
		OS: 'linux'
		Arch: 'amd64'
	}
}
```

`SourceDirectories` is what operations may read: GOROOT and the module cache.

## Build a Go module

Next to `go.mod`, add a `recipe.sml`:

```
Name: 'my-module'
Language: 'Go|0'
Version: 1.0.0
Tests: {
	Build: true
	Run: true
}
```

and a `package-lock.sml` that points at this extension (`soup restore` cannot write it, the
package feed does not know Go):

```
Version: 6
Closure: {
	Go: {
		'my-module': { Version: './', Build: '0', Tool: '0' }
	}
}
Builds: {
	'0': {
		Wren: {
			'soup|go': { Version: '/path/to/soup-go/code/extension/' }
		}
	}
}
Tools: {
	'0': {

	}
}
```

Then:

```
soup build path/to/module            # binaries in <target>/bin, test binaries in <target>/test
soup build path/to/module -flavor Release
soup build path/to/module -architecture arm64   # cross build; tests are built, not run
soup run path/to/module
soup target path/to/module           # prints the target directory
```

All recipe keys (`Packages`, `Tags`, `CompilerFlags`, `LinkerFlags`, `Run`, `Executables`,
`Tests.{Build, Run, SkipRun, Arguments, Timeout, TempDirectory, Environment}`) are described in
[docs/design.md](docs/design.md#recipe-schema).

Keep Soup's output outside the Go module: put a `root-recipe.sml` with `OutputRoot` in a directory
above the module (as this repository does), or give the output directory a name starting with `.`
or `_`. Otherwise `./...` finds the copied test mains in it.

To compile the standard library once for several modules, give it a recipe of its own
(`samples/std`) and list that under `Dependencies.Runtime` (`samples/hello-shared-std`).

## Repository

```
code/extension/           the extension: tasks/ talk to Soup, planner/ is pure logic
code/extension-tests/     unit tests
code/test/, code/test-host/   a small Wren test runner
samples/                  hello, multi, thirdparty, variants (build tag, .syso), options (recipe
                          options, checked by its tests), vendored, std, hello-shared-std
scripts/e2e.sh            end to end checks
docs/design.md            the design
```

## Tests

```
./run-tests.sh                              # unit tests; needs cc and Soup's Wren library
SOUP=/path/to/soup ./scripts/e2e.sh         # builds every sample, checks output and rebuilds
```

`e2e.sh` deletes `out/go` and `out/e2e` first (set `KEEP=1` to keep them). It compares the sample
binaries' output with binaries built by `go build`, checks that a second build does nothing, that
touching a file rebuilds only what depends on it, that new source files, embedded files and
directories are picked up, that a failing test and a package that cannot be loaded fail the build
with their message, the recipe options (`Executables`, `Tests.*`, from inside a test), a vendor
directory, the Release flavor, a build tag, a `.syso` file, and a cross build for the other
architecture (ELF machine of every binary, target of every archive).

## Limitations

- No cgo (`CGO_ENABLED=0` always), race detector, coverage, PGO, `-trimpath`, or build modes other
  than `exe`. Files that import "C" are left out, as `CGO_ENABLED=0 go build` leaves them out;
  when that leaves no package at all the build fails and names the packages that use cgo.
- Binaries carry no module or VCS information: `runtime/debug.ReadBuildInfo()` reports `ok ==
  false`. They have no build ID either, so they are not byte-identical to `go build`'s.
- Tests: the first failing test binary stops the build (`go test` runs them all); there is no vet
  step; a passing test reruns only when its binary or a file it read changes.
- Tests get a `HOME` below the target directory and a `TMPDIR` of their own below `/tmp/`
  (`/tmp/sg<hash>`; `Tests.TempDirectory` changes the base). Both are emptied before and after
  every run, and the `TMPDIR` only exists while the test runs. They also get the build's module
  cache and no network (`GOPROXY=off`). `Tests.Environment` cannot set `HOME`, `TMPDIR` or
  `PWD`. Tests that need Docker, a
  real home directory or other machine state fail or have to be listed under `Tests.SkipRun`.
- Tests only run when the target architecture is the machine's own; a cross build builds them.
- A module with a `vendor` directory is built from it, as `go build` does. Workspaces
  (`go.work`) are off.
- Nothing is blocked: Soup's Linux monitor records the files an operation touches and does not
  stop it from reading or writing anywhere the user can.
- Test runs are cached by what Soup's monitor observed. Tests that touch shared or vanishing
  paths run again on builds where nothing changed, and a test that relies on `SIGSTOP` fails
  under the monitor; see "Soup core: known gaps affecting test-run caching" in the design.
- Soup prints two warning lines for each Go tool operation ("observed as both input and
  output"); they are harmless.
- One version of each module per recipe, compiled by that recipe. Only the standard library can be
  shared between recipes.
- Adding a source file to the extension itself needs an edit of `code/extension/recipe.sml`.
- Linux only. Windows needs environment variables on Soup operations and a pack tool.
