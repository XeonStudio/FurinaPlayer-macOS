#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

VERSION_TAG="v1.12.00.001.1215"
APP_NAME="FurinaPlayer.app"
BUILD_DIR="$ROOT_DIR/build"
APP_PATH="$BUILD_DIR/$APP_NAME"
DMG_NAME="FurinaPlayer-macOS-${VERSION_TAG}-Universal.dmg"
PKG_NAME="FurinaPlayer-macOS-${VERSION_TAG}-Universal.pkg"
DMG_PATH="$BUILD_DIR/$DMG_NAME"
PKG_PATH="$BUILD_DIR/$PKG_NAME"

"$ROOT_DIR/Scripts/build_app.sh" release

if [ ! -d "$APP_PATH" ]; then
    echo "Error: $APP_PATH was not created."
    exit 1
fi

STAGING_DIR="$(mktemp -d)/dmg_stage"
mkdir -p "$STAGING_DIR"
cp -R "$APP_PATH" "$STAGING_DIR/$APP_NAME"
ln -s /Applications "$STAGING_DIR/Applications"

rm -f "$DMG_PATH" "$PKG_PATH"
echo "Creating compressed DMG image: $DMG_PATH"
hdiutil create \
    -volname "FurinaPlayer macOS" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

rm -rf "$(dirname "$STAGING_DIR")"

echo "Creating component PKG installer: $PKG_PATH"
pkgbuild \
    --component "$APP_PATH" \
    --install-location "/Applications" \
    --identifier "com.xeonstudio.furinaplayer.macos" \
    --version "1.12.00.001" \
    "$PKG_PATH"

hdiutil verify "$DMG_PATH"
ls -lh "$DMG_PATH" "$PKG_PATH"
