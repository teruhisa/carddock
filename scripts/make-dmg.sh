#!/bin/bash
# Builds .build/CardDock.app and packages a drag-to-Applications .dmg plus SHA-256 checksum into dist/.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' App/Info.plist)}"
ARCH_LABEL="${ARCH_LABEL:-macos}"

if [ "${SKIP_BUILD:-0}" != "1" ]; then
  ./scripts/make-app.sh
fi

APP=".build/CardDock.app"
STAGE=".build/dmg-stage"
DIST="dist"
DMG="${DIST}/CardDock-${VERSION}-${ARCH_LABEL}.dmg"
SUMS="${DIST}/SHA256SUMS.txt"

rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE" "$DIST"
cp -R "$APP" "$STAGE/CardDock.app"
ln -s /Applications "$STAGE/Applications"

hdiutil create \
  -volname "CardDock ${VERSION}" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  "$DMG" >/dev/null

rm -rf "$STAGE"

(cd "$DIST" && shasum -a 256 "CardDock-${VERSION}-${ARCH_LABEL}.dmg" > SHA256SUMS.txt)
echo "Created $DMG"
cat "$SUMS"
