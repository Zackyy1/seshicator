#!/usr/bin/env bash
# Builds release binaries and assembles build/Claudicator.app (ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
swift build -c "$CONFIG" --product Claudicator
swift build -c "$CONFIG" --product claudicator-hook
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/Claudicator.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$BIN/Claudicator" "$BIN/claudicator-hook" "$APP/Contents/MacOS/"
codesign --force --sign - "$APP/Contents/MacOS/claudicator-hook"
codesign --force --sign - "$APP"
echo "Built $APP"
