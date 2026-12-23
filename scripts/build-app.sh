#!/usr/bin/env bash
# Builds release binaries and assembles build/Seshicator.app (ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
swift build -c "$CONFIG" --product Seshicator
swift build -c "$CONFIG" --product seshicator-hook
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/Seshicator.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$BIN/Seshicator" "$BIN/seshicator-hook" "$APP/Contents/MacOS/"
codesign --force --sign - "$APP/Contents/MacOS/seshicator-hook"
codesign --force --sign - "$APP"
echo "Built $APP"
