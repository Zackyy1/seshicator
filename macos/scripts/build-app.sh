#!/usr/bin/env bash
# Builds release binaries and assembles build/Seshicator.app (ad-hoc signed).
# Usage: build-app.sh [release|debug] [extra swift build flags, e.g. --arch arm64 --arch x86_64]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
shift || true
swift build -c "$CONFIG" --product Seshicator "$@"
swift build -c "$CONFIG" --product seshicator-hook "$@"
BIN="$(swift build -c "$CONFIG" "$@" --show-bin-path)"

APP="build/Seshicator.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp "$BIN/Seshicator" "$BIN/seshicator-hook" "$APP/Contents/MacOS/"
codesign --force --sign - "$APP/Contents/MacOS/seshicator-hook"
codesign --force --sign - "$APP"
echo "Built $APP"
