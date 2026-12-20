# soup-go

A [Soup](https://github.com/SoupBuild/Soup) language extension that builds Go modules.

`go list` decides what has to be built; Soup runs every compile, assemble, link and test as its own
operation, so Go code gets Soup's incremental builds, sandboxing and dependency graph. The design,
with every place it differs from `go build`, is in [docs/design.md](docs/design.md).

## Prerequisites

- Linux, amd64 or arm64.
- A Soup client that knows the `Go` language and has the fixes this extension needed. Today that
  is the patched client built from the `soup` repository next to this one
  (`/workspaces/repos/soup/out/run/bin/soup`); the released `soup` does not work.
- A Go toolchain (developed against 1.27.5). It does not need to be on the `PATH`.
- Every module the build needs is already in the module cache. The build never uses the network:
  run `go mod download` yourself first.

## Register the Go SDK

Add the toolchain to the `SDKs` list in `~/.soup/local-user-config.sml`:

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
soup run path/to/module
soup target path/to/module           # prints the target directory
```

All recipe keys (`Packages`, `Tags`, `CompilerFlags`, `LinkerFlags`, `Run`, `Executables`,
`Tests.{Build, Run, SkipRun, Arguments, Timeout, Environment}`) are described in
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
samples/                  hello, multi, thirdparty, std, hello-shared-std
scripts/e2e.sh            end to end checks
docs/design.md            the design
```

## Tests

```
./run-tests.sh                              # unit tests; needs cc and Soup's Wren library
SOUP=/path/to/soup ./scripts/e2e.sh         # builds every sample, checks output and rebuilds
```

`e2e.sh` deletes `out/go` first (set `KEEP=1` to keep it). It compares the sample binaries'
output with binaries built by `go build`, checks that a second build does nothing, that touching a
file rebuilds only what depends on it, that new source and embedded files are picked up, and that
a failing test fails the build.

## Limitations

- No cgo (`CGO_ENABLED=0` always), race detector, coverage, PGO, `-trimpath`, or build modes other
  than `exe`. A package with cgo files fails the build with a message naming it.
- Binaries carry no module or VCS information: `runtime/debug.ReadBuildInfo()` reports `ok ==
  false`. They have no build ID either, so they are not byte-identical to `go build`'s.
- Tests: the first failing test binary stops the build (`go test` runs them all); there is no vet
  step; a passing test reruns only when its binary or a file it read changes.
- Tests run in Soup's sandbox. They can read the module, GOROOT, the module cache and the target
  directory, and write only below the target directory; `TMPDIR` and `HOME` point there. A test
  that writes elsewhere (a hard-coded `/tmp`), or needs the network, Docker or a real home
  directory, fails or has to be listed under `Tests.SkipRun`.
- Soup's Linux monitor resolves paths given relative to a directory handle (`openat` with a
  directory file descriptor) against the working directory. Go's `os.RemoveAll` and `os.Root` do
  that, so such accesses are recorded, and checked, under the wrong path.
- Soup prints two warning lines for each Go tool operation ("observed as both input and
  output"); they are harmless.
- One version of each module per recipe, compiled by that recipe. Only the standard library can be
  shared between recipes.
- Adding a source file to the extension itself needs an edit of `code/extension/recipe.sml`.
- Linux only. Windows needs environment variables on Soup operations and a pack tool.
