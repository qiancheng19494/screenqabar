#!/bin/bash
# Builds ScreenQABar.app (menu bar app), then packages a .dmg and a .zip.
set -euo pipefail
cd "$(dirname "$0")"

ROOT="$(pwd)"
VERSION="0.11.0"
APP="$ROOT/build/ScreenQABar.app"
BIN="$APP/Contents/MacOS/ScreenQABar"
CACHE="$ROOT/.swift-cache"

echo "==> compiling Swift sources"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O \
  -swift-version 5 \
  -module-cache-path "$CACHE" \
  -framework AppKit \
  -framework Vision \
  -framework Carbon \
  -framework Security \
  src/*.swift \
  -o "$BIN"

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp scripts/pearson_auto.py "$APP/Contents/Resources/pearson_auto.py"

echo "==> rendering icon"
mkdir -p "$ROOT/build"
swiftc -O -module-cache-path "$CACHE" scripts/make-icon.swift -o "$ROOT/build/make-icon"
"$ROOT/build/make-icon" "$ROOT/build/icon-1024.png"

ICONSET="$ROOT/build/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
render() { # size filename
  sips -z "$1" "$1" "$ROOT/build/icon-1024.png" --out "$ICONSET/$2" >/dev/null
}
render 16   "icon_16x16.png"
render 32   "icon_16x16@2x.png"
render 32   "icon_32x32.png"
render 64   "icon_32x32@2x.png"
render 128  "icon_128x128.png"
render 256  "icon_128x128@2x.png"
render 256  "icon_256x256.png"
render 512  "icon_256x256@2x.png"
render 512  "icon_512x512.png"
render 1024 "icon_512x512@2x.png"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

IDENTITY="${SQA_SIGN_IDENTITY:-Screen QABar Dev}"
if security find-identity -v -p codesigning 2>/dev/null | grep -qF "$IDENTITY"; then
  echo "==> codesigning ($IDENTITY)"
  codesign --force --deep --sign "$IDENTITY" "$APP" >/dev/null
else
  echo "==> codesigning (identifier-stable ad-hoc)"
  # 固定 designated requirement：只用 bundle id，不用 cdhash。
  # 这样每次重新编译签名后 TCC（录屏/辅助功能）授权仍然匹配，
  # 不会每次更新 App 都重新弹权限窗口。
  xattr -cr "$APP"
  codesign --force --sign - \
    --identifier com.qiancheng.screenqabar \
    --requirements '=designated => identifier "com.qiancheng.screenqabar"' \
    "$APP" >/dev/null
fi
codesign --verify --verbose=1 "$APP" 2>&1 | sed 's/^/    /'

echo "==> packaging"
DMG="$ROOT/build/ScreenQABar-$VERSION.dmg"
ZIP="$ROOT/build/ScreenQABar-$VERSION.zip"
rm -f "$DMG" "$ZIP"
hdiutil create -volname "Screen Q&A" -srcfolder "$APP" -ov -format UDZO "$DMG" >/dev/null
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

echo "built:"
echo "  app: $APP"
echo "  dmg: $DMG"
echo "  zip: $ZIP"
