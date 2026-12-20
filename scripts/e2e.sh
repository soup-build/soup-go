#!/bin/bash
# End to end checks: builds every sample with Soup, runs what was built and checks that
# rebuilds do only the work they have to. Exits non-zero on the first failure.
#
#   SOUP   the soup executable        (default: soup on the PATH)
#   GO     the go command to compare against (default: GoExecutable of the registered Go SDK)
#   KEEP=1 keep the output of previous runs instead of starting clean

set -u -o pipefail

ROOT=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )/.." &> /dev/null && pwd )
SOUP=${SOUP:-soup}
if [ -z "${GO:-}" ]; then
	GO=$(sed -n "s/^[[:space:]]*GoExecutable: '\(.*\)'$/\1/p" "$HOME/.soup/local-user-config.sml" 2>/dev/null | head -1)
fi
if [ -z "$GO" ] || [ ! -x "$GO" ]; then
	echo "Cannot find the go command. Set GO or register the Go SDK (see README)." >&2
	exit 2
fi

WORK=$ROOT/out/e2e
LOG=$WORK/last-build.log
SAMPLES=$ROOT/samples
export CGO_ENABLED=0

fail() {
	echo "FAIL: $*" >&2
	if [ -f "$LOG" ]; then
		echo "---- last build output (tail) ----" >&2
		grep -v 'observed as both input and output\|Removing from input list' "$LOG" | tail -40 >&2
	fi
	exit 1
}

step() { echo "== $*"; }

# build <sample> [soup arguments]: build and keep the output in $LOG. Returns soup's status.
build() {
	local sample=$1
	shift
	"$SOUP" build "$SAMPLES/$sample" "$@" > "$LOG" 2>&1
}

must_build() { build "$@" || fail "soup build $1 failed"; }

# ran <text>: did the last build run an operation whose title starts with the text?
ran() { grep -q "^[0-9]*>$1" "$LOG"; }
must_run() { ran "$1" || fail "expected the build to run: $1"; }
# For checks on a first build: nothing can be said about what ran when the output was kept
first_must_run() { [ -z "$FRESH" ] || must_run "$1"; }
must_not_run() { if ran "$1"; then fail "the build was not expected to run: $1 ($(grep -c "^[0-9]*>$1" "$LOG") operations)"; fi; }

# Titles of the operations that turn sources into binaries
BUILD_STEPS=("Compile " "Symabis " "Assemble " "Pack " "Link " "Copy test main " "WriteFile " "MakeDir ")

must_be_idle() {
	for title in "${BUILD_STEPS[@]}" "Load Go packages" "Test "; do must_not_run "$title"; done
}

# target <sample> [soup arguments]: the target directory of a build
target() {
	local sample=$1
	shift
	"$SOUP" target "$SAMPLES/$sample" "$@" | tail -1
}

expect_output() {
	local what=$1 expected=$2 actual=$3
	if [ "$expected" != "$actual" ]; then
		echo "expected:" >&2; echo "$expected" >&2
		echo "actual:" >&2; echo "$actual" >&2
		fail "$what: unexpected output"
	fi
}

restore() {
	# Undo whatever a check changed in the samples
	rm -f "$SAMPLES/multi/internal/textutil/zz_e2e.go" "$SAMPLES/multi/greet/templates/zz_e2e.txt"
	if [ -f "$WORK/greet_test.go.orig" ]; then
		cp "$WORK/greet_test.go.orig" "$SAMPLES/multi/greet/greet_test.go"
		rm -f "$WORK/greet_test.go.orig"
	fi
}
trap restore EXIT

FRESH=
if [ -z "${KEEP:-}" ]; then
	FRESH=1
	step "clean"
	rm -rf "$ROOT/out/go" "$WORK"
fi
mkdir -p "$WORK"
restore

###############################################################################
step "hello: build and run"
must_build hello
expect_output "hello" "Hello World, Soup Style!" "$("$(target hello)bin/hello")"

###############################################################################
step "multi: build, run the tests, run the binaries"
must_build multi
MULTI=$(target multi)
for name in cmd/a fastsum greet internal/textutil; do
	first_must_run "Test example.com/multi/$name$"
done
[ -x "$MULTI/test/example.com,multi,greet.test" ] || fail "missing test binary for greet"

step "multi: same output as binaries built by go build"
(cd "$SAMPLES/multi" && "$GO" build -o "$WORK/go-a" ./cmd/a && "$GO" build -o "$WORK/go-b" ./cmd/b) || fail "go build multi"
expect_output "multi cmd/a" "$("$WORK/go-a")" "$("$MULTI/bin/a")"
expect_output "multi cmd/b" "$("$WORK/go-b" gopher)" "$("$MULTI/bin/b" gopher)"
expect_output "multi cmd/a first line" "Hello, a!" "$("$MULTI/bin/a" | head -1)"

step "multi: soup run starts the main package named by Run"
expect_output "soup run multi" "$("$WORK/go-a")" "$("$SOUP" run "$SAMPLES/multi" 2>/dev/null | grep -v '^[0-9]*>' )"

step "multi: packed archives are what go tool pack writes"
# The pack step is a shell script (see GoPlanner.PackScript). Redo it with the real tool.
(cd "$WORK" && "$GO" build -o "$WORK/pack" cmd/pack) || fail "go build cmd/pack"
for package in runtime example.com,multi,fastsum; do
	rm -rf "$WORK/pack-check" && mkdir -p "$WORK/pack-check"
	# The objects in the order they were appended: everything after the compiler's two entries
	objects=()
	while IFS= read -r name; do
		# An archive keeps 16 bytes of a name: find the object it was
		if [ ! -f "$MULTI/obj/$package.asm/$name" ]; then
			matches=("$MULTI/obj/$package.asm/$name"*)
			[ "${#matches[@]}" -eq 1 ] && [ -f "${matches[0]}" ] || fail "$package.a: cannot tell which object the entry $name is"
			name=$(basename "${matches[0]}")
		fi
		cp "$MULTI/obj/$package.asm/$name" "$WORK/pack-check/$name"
		objects+=("$WORK/pack-check/$name")
	done < <("$WORK/pack" t "$MULTI/obj/$package.a" | grep -v '^__\.PKGDEF$\|^_go_\.o$')
	[ "${#objects[@]}" -eq "$(ls "$MULTI/obj/$package.asm/" | grep -c '\.o$')" ] || fail "$package.a: entries differ from the assembled objects"
	# pack records the mode of each file; the script always writes 644
	chmod 644 "${objects[@]}"
	cp "$MULTI/obj/$package.asm/compile.a" "$WORK/pack-check/reference.a"
	"$WORK/pack" r "$WORK/pack-check/reference.a" "${objects[@]}" || fail "pack r"
	cmp -s "$WORK/pack-check/reference.a" "$MULTI/obj/$package.a" || fail "$package.a differs from what go tool pack writes"
	echo "   $package.a: ${#objects[@]} objects, identical"
done

###############################################################################
step "multi: a second build does nothing"
must_build multi
must_be_idle

step "multi: touching a leaf source rebuilds only what depends on it"
touch "$SAMPLES/multi/internal/textutil/textutil.go"
must_build multi
must_run "Compile example.com/multi/internal/textutil$"
must_run "Compile example.com/multi/greet$"
must_run "Link example.com/multi/cmd/b$"
must_run "Test example.com/multi/internal/textutil$"
must_not_run "Compile example.com/multi/fastsum"
must_not_run "Link example.com/multi/fastsum.test"
must_not_run "Test example.com/multi/fastsum"
must_not_run "Compile fmt$"
must_not_run "Compile runtime$"
must_not_run "Symabis "
must_not_run "Copy test main "
# The loader read the file (its imports may have changed), so it runs again
must_run "Load Go packages"
must_build multi
must_be_idle

step "multi: a new Go file is picked up"
cat > "$SAMPLES/multi/internal/textutil/zz_e2e.go" <<'EOG'
package textutil

// AddedByE2E only exists while scripts/e2e.sh runs.
func AddedByE2E() string { return "added-by-e2e-marker" }
EOG
must_build multi
must_run "Load Go packages"
must_run "Compile example.com/multi/internal/textutil$"
grep -q "added-by-e2e-marker" "$MULTI/obj/example.com,multi,internal,textutil.a" || fail "the new file was not compiled"
must_not_run "Compile fmt$"
rm -f "$SAMPLES/multi/internal/textutil/zz_e2e.go"
must_build multi
must_run "Load Go packages"
if grep -q "added-by-e2e-marker" "$MULTI/obj/example.com,multi,internal,textutil.a"; then fail "the removed file is still compiled in"; fi

step "multi: a new embedded file is picked up"
printf 'Howdy %%s\n' > "$SAMPLES/multi/greet/templates/zz_e2e.txt"
must_build multi
must_run "Load Go packages"
# (grep without -q: it reads everything, so the program is not ended by a closed pipe)
"$MULTI/bin/a" | grep "zz_e2e.txt" > /dev/null || fail "the new embedded file is not in the binary"
rm -f "$SAMPLES/multi/greet/templates/zz_e2e.txt"
must_build multi
if "$MULTI/bin/a" | grep "zz_e2e.txt" > /dev/null; then fail "the removed embedded file is still in the binary"; fi
expect_output "multi cmd/a after restore" "$("$WORK/go-a")" "$("$MULTI/bin/a")"
must_build multi
must_be_idle

step "multi: a failing test fails the build with the test's output"
cp "$SAMPLES/multi/greet/greet_test.go" "$WORK/greet_test.go.orig"
sed -i 's/got != "Hello, Soup!"/got != "Goodbye, Soup!"/' "$SAMPLES/multi/greet/greet_test.go"
if build multi; then fail "the build passed with a broken test"; fi
grep -q -- "--- FAIL: TestHello" "$LOG" || fail "the failing test is not named in the build output"
grep -q 'Hello = "Hello, Soup!"' "$LOG" || fail "the test's message is not in the build output"
restore
must_build multi
must_run "Test example.com/multi/greet$"
must_build multi
must_be_idle

###############################################################################
step "thirdparty: build, test, same output as go build"
must_build thirdparty
THIRD=$(target thirdparty)
first_must_run "Compile github.com/google/uuid$"
first_must_run "Assemble github.com/cespare/xxhash/v2 "
first_must_run "Test example.com/thirdparty$"
(cd "$SAMPLES/thirdparty" && "$GO" build -o "$WORK/go-thirdparty" .) || fail "go build thirdparty"
expect_output "thirdparty" "$("$WORK/go-thirdparty")" "$("$THIRD/bin/thirdparty")"
must_build thirdparty
must_be_idle

###############################################################################
step "std: build the shared standard library"
must_build std
STD=$(target std)
count=$(ls "$STD/obj/" | grep -c '\.a$')
[ "$count" -gt 200 ] || fail "std: only $count archives"
echo "   $count archives"
must_build std
must_be_idle

step "hello-shared-std: compiles no standard library package of its own"
must_build hello-shared-std
SHARED=$(target hello-shared-std)
first_must_run "Compile example.com/hello-shared-std$"
[ "$(grep -c '^[0-9]*>Compile ' "$LOG")" -le 1 ] || fail "expected exactly one compile, got: $(grep '^[0-9]*>Compile ' "$LOG" | head -5)"
[ "$(ls "$SHARED/obj/" | grep -c '\.a$')" -eq 1 ] || fail "hello-shared-std has standard library archives of its own"
expect_output "hello-shared-std" "HELLO FROM A SHARED STANDARD LIBRARY 1" "$("$SHARED/bin/hello-shared-std")"
must_build hello-shared-std
must_be_idle

###############################################################################
step "variants: a build tag and a prebuilt object file (.syso)"
must_build variants
VARIANTS=$(target variants)
(cd "$SAMPLES/variants" && "$GO" build -tags fancy -o "$WORK/go-variants" .) || fail "go build variants"
expect_output "variants" "$("$WORK/go-variants")" "$("$VARIANTS/bin/variants")"
expect_output "variants" "flavor: fancy
blob: 20261220 (syso)" "$("$VARIANTS/bin/variants")"
"$WORK/pack" t "$VARIANTS/obj/example.com,variants,blob.a" | grep '\.syso$' > /dev/null || fail "the .syso file is not in the archive of its package"
must_build variants
must_be_idle

###############################################################################
step "multi: Release flavor"
must_build multi -flavor Release
RELEASE=$(target multi -flavor Release)
[ "$RELEASE" != "$MULTI" ] || fail "Release and Debug share a target directory"
first_must_run "Compile example.com/multi/greet$"
first_must_run "Test example.com/multi/greet$"
expect_output "multi cmd/a (Release)" "$("$WORK/go-a")" "$("$RELEASE/bin/a")"
if cmp -s "$RELEASE/bin/a" "$MULTI/bin/a"; then fail "the Release binary is the Debug binary"; fi
# Debug turns optimisation off for the main module (-N -l): its code is larger
[ "$(stat -c %s "$RELEASE/bin/a")" -lt "$(stat -c %s "$MULTI/bin/a")" ] || fail "the Release binary is not smaller than the Debug one"
must_build multi -flavor Release
must_be_idle
must_build multi
must_be_idle

###############################################################################
# elf_machine <file>: the e_machine field of an ELF file, as od prints it
elf_machine() { od -An -t x2 -j 18 -N 2 "$1" | tr -d ' '; }
HOST_MACHINE=$(elf_machine "$MULTI/bin/a")
case "$HOST_MACHINE" in
	003e) CROSS=arm64; CROSS_MACHINE=00b7 ;;
	00b7) CROSS=x64; CROSS_MACHINE=003e ;;
	*) fail "unexpected ELF machine of a host binary: $HOST_MACHINE" ;;
esac
CROSS_GOARCH=${CROSS/x64/amd64}

step "multi: cross build for $CROSS, tests built and not run"
must_build multi -architecture $CROSS
CROSSDIR=$(target multi -architecture $CROSS)
[ "$CROSSDIR" != "$MULTI" ] || fail "$CROSS and the host architecture share a target directory"
must_not_run "Test "
first_must_run "Tests are built but not run"
first_must_run "Assemble internal/cpu cpu.s"
for file in "$CROSSDIR"/bin/a "$CROSSDIR"/bin/b "$CROSSDIR"/test/*; do
	[ "$(elf_machine "$file")" = "$CROSS_MACHINE" ] || fail "$file is not a $CROSS binary (ELF machine $(elf_machine "$file"))"
done
[ "$(ls "$CROSSDIR/test/" | wc -l)" -eq 4 ] || fail "expected 4 test binaries for $CROSS"
# Every archive, the standard library included, holds objects for the target
count=0
for archive in "$CROSSDIR"/obj/*.a; do
	head -c 256 "$archive" | grep -a -q "^go object linux $CROSS_GOARCH " || fail "$archive is not compiled for $CROSS_GOARCH"
	count=$((count + 1))
done
echo "   $count archives, 2 binaries and 4 test binaries for linux/$CROSS_GOARCH"
must_build multi -architecture $CROSS
must_be_idle

step "hello-shared-std: cross build for $CROSS with the standard library of the dependency"
must_build hello-shared-std -architecture $CROSS
CROSSSHARED=$(target hello-shared-std -architecture $CROSS)
[ "$(elf_machine "$CROSSSHARED/bin/hello-shared-std")" = "$CROSS_MACHINE" ] || fail "hello-shared-std is not a $CROSS binary"
[ "$(ls "$CROSSSHARED/obj/" | grep -c '\.a$')" -eq 1 ] || fail "hello-shared-std ($CROSS) has standard library archives of its own"

echo "PASS"
