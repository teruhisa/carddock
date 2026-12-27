#!/bin/bash
# Builds .build/CardImport.app: release binary + App/Info.plist, ad-hoc signed.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/CardImport"
APP=".build/CardImport.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/CardImport"
cp App/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - --deep "$APP"
echo "Built $APP"
