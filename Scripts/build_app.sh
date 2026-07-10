#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
BUILD="$ROOT/build"
APP="$BUILD/Codex Account Switcher.app"
CONTENTS="$APP/Contents"

cd "$ROOT"
swift build -c release

rm -rf "$APP" "$BUILD/AppIcon.iconset" "$BUILD/AppIcon.png"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$BUILD/AppIcon.iconset"
cp "$ROOT/.build/release/CodexAccountSwitcher" "$CONTENTS/MacOS/CodexAccountSwitcher"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"

swift "$ROOT/Scripts/make_icon.swift" "$BUILD/AppIcon.png"
for spec in \
  "16 icon_16x16.png" "32 icon_16x16@2x.png" \
  "32 icon_32x32.png" "64 icon_32x32@2x.png" \
  "128 icon_128x128.png" "256 icon_128x128@2x.png" \
  "256 icon_256x256.png" "512 icon_256x256@2x.png" \
  "512 icon_512x512.png" "1024 icon_512x512@2x.png"; do
  size="${spec%% *}"
  name="${spec#* }"
  sips -z "$size" "$size" "$BUILD/AppIcon.png" --out "$BUILD/AppIcon.iconset/$name" >/dev/null
done
iconutil -c icns "$BUILD/AppIcon.iconset" -o "$CONTENTS/Resources/AppIcon.icns"

codesign --force --deep --sign - "$APP"
plutil -lint "$CONTENTS/Info.plist"
codesign --verify --deep --strict "$APP"
echo "$APP"
