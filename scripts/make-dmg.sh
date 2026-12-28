#!/bin/bash
# Builds .build/CardDock.app and packages a drag-to-Applications .dmg plus SHA-256 checksum.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' App/Info.plist)}"
ARCH_LABEL="${ARCH_LABEL:-macos}"

./scripts/make-app.sh

APP=".build/CardDock.app"
STAGE=".build/dmg-stage"
DMG=".build/CardDock-${VERSION}-${ARCH_LABEL}.dmg"
SUMS=".build/SHA256SUMS.txt"

rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/CardDock.app"
ln -s /Applications "$STAGE/Applications"

hdiutil create \
  -volname "CardDock ${VERSION}" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  "$DMG" >/dev/null

rm -rf "$STAGE"

shasum -a 256 "$DMG" | awk '{print $1 "  " $2}' | sed 's|\.build/||' > "$SUMS"
echo "Created $DMG"
cat "$SUMS"
