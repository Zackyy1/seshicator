#!/usr/bin/env bash
# Runs the test suite. With only Command Line Tools installed, Swift Testing lives
# outside the default search path, so point the compiler and linker at it. The
# _Testing_Foundation overlay ships without a module there, so cross-import overlays are off.
set -euo pipefail
cd "$(dirname "$0")/.."
DEV_DIR="$(xcode-select -p)"
if [[ "$DEV_DIR" == *CommandLineTools* ]]; then
  F="$DEV_DIR/Library/Developer/Frameworks"
  L="$DEV_DIR/Library/Developer/usr/lib"
  exec swift test -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays -Xswiftc -F -Xswiftc "$F" -Xlinker -F -Xlinker "$F" \
    -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L" "$@"
fi
exec swift test "$@"
