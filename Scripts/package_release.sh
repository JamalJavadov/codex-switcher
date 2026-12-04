#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
BUILD="$ROOT/build"
APP_NAME="Codex Account Switcher"
ASSET=Codex-Account-Switcher-macOS.dmg

"$ROOT/Scripts/build_app.sh" --universal
lipo "$BUILD/$APP_NAME.app/Contents/MacOS/CodexAccountSwitcher" -verify_arch arm64 x86_64

STAGING=$(mktemp -d "$BUILD/release.XXXXXXXX")
trap 'rm -rf "$STAGING"' EXIT
mkdir "$STAGING/image"
ditto "$BUILD/$APP_NAME.app" "$STAGING/image/$APP_NAME.app"
ln -s /Applications "$STAGING/image/Applications"

hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$STAGING/image" \
  -format UDZO -ov "$STAGING/$ASSET"
hdiutil verify "$STAGING/$ASSET"
(
  cd "$STAGING"
  shasum -a 256 "$ASSET" > "$ASSET.sha256"
)
mv "$STAGING/$ASSET" "$STAGING/$ASSET.sha256" "$BUILD/"
echo "$BUILD/$ASSET"
