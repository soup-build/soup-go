#!/bin/bash
# Runs the Wren unit tests of the extension.
#
# soup-cpp runs its tests with Soup's generate-test tool (`soup run ../soup/code/generate-test/`).
# That needs a built Soup checkout next to this repository and has no stand-in for preprocessor
# operations, so these tests use a small host of their own (code/test-host) linked against the
# Wren library Soup has already built on this machine.

# Stop on first error
set -e

ROOT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
SOUP_HOME=${SOUP_HOME:-$HOME/.soup}

WREN_LIBRARY=$(ls "$SOUP_HOME"/out/c/mwasplund/wren/*/*/bin/libwren.a 2>/dev/null | head -1)
BUILD_UTILS=$(ls -d "$SOUP_HOME"/packages/Wren/soup/build-utils/*/ 2>/dev/null | sort -V | tail -1)
if [ -z "$WREN_LIBRARY" ] || [ -z "$BUILD_UTILS" ]; then
	echo "Cannot find the Wren library or soup|build-utils under $SOUP_HOME." >&2
	echo "Build any Soup package once (for example samples/hello) so Soup fetches and builds them." >&2
	exit 1
fi

WREN_ROOT=$(dirname "$(dirname "$WREN_LIBRARY")")
HOST=$ROOT_DIR/out/test-host/wren-test-host
mkdir -p "$(dirname "$HOST")"
if [ ! -x "$HOST" ] || [ "$ROOT_DIR/code/test-host/wren-test-host.c" -nt "$HOST" ]; then
	${CC:-cc} -O2 -o "$HOST" "$ROOT_DIR/code/test-host/wren-test-host.c" \
		-I"$WREN_ROOT/include/wren" "$WREN_LIBRARY" -lm
fi

"$HOST" "$ROOT_DIR/code/run-tests.wren" "$ROOT_DIR/code/test" --bundle "soup|build-utils=$BUILD_UTILS"
