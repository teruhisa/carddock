#!/bin/bash
# Builds .build/CardDock.app: release binary + App/Info.plist, ad-hoc signed.
# Set UNIVERSAL=1 to build a universal (arm64 + x86_64) macOS binary.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "${UNIVERSAL:-0}" = "1" ]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/CardDock"
else
  swift build -c release
  BIN="$(swift build -c release --show-bin-path)/CardDock"
fi

APP=".build/CardDock.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/CardDock"
cp App/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - --deep "$APP"
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/CardDock"))"
