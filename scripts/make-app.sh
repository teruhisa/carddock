#!/bin/bash
# Builds .build/CardDock.app: release binary + App/Info.plist, ad-hoc signed.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/CardDock"
APP=".build/CardDock.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/CardDock"
cp App/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - --deep "$APP"
echo "Built $APP"
