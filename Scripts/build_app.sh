#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="${1:-release}"
ARCH_FLAGS=(--arch x86_64 --arch arm64)
SHORT_VER="1.12.00.001"
BUILD_NUM="1215"

echo "Building Universal Binary ($CONFIG, x86_64 + arm64, macOS 12.0+)..."
swift build -c "$CONFIG" "${ARCH_FLAGS[@]}"

BIN_PATH="$(swift build -c "$CONFIG" "${ARCH_FLAGS[@]}" --show-bin-path)/FurinaPlayer"
APP_DIR="$ROOT_DIR/build/FurinaPlayer.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
SRC_RES_DIR="$ROOT_DIR/Sources/FurinaPlayerApp/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/FurinaPlayer"
chmod +x "$MACOS_DIR/FurinaPlayer"

if [ -d "$SRC_RES_DIR/Pet" ]; then
    cp -R "$SRC_RES_DIR/Pet" "$RESOURCES_DIR/Pet"
fi

if [ -d "$SRC_RES_DIR/NowPlayingThemes" ]; then
    cp -R "$SRC_RES_DIR/NowPlayingThemes" "$RESOURCES_DIR/NowPlayingThemes"
fi

mkdir -p "$RESOURCES_DIR/opra"
if [ -f "$HOME/Library/Application Support/FurinaPlayer/opra/database_v1.jsonl" ]; then
    cp "$HOME/Library/Application Support/FurinaPlayer/opra/database_v1.jsonl" "$RESOURCES_DIR/opra/database_v1.jsonl"
elif [ -f "$HOME/Library/Application Support/ECHO Community/opra/database_v1.jsonl" ]; then
    cp "$HOME/Library/Application Support/ECHO Community/opra/database_v1.jsonl" "$RESOURCES_DIR/opra/database_v1.jsonl"
else
    curl -fsSL --connect-timeout 10 "https://opra.roonlabs.net/database_v1.jsonl" -o "$RESOURCES_DIR/opra/database_v1.jsonl" || true
fi

if [ -f "$SRC_RES_DIR/AppLogo.png" ]; then
    ICONSET_WORK="$(mktemp -d)"
    ICONSET_DIR="$ICONSET_WORK/FurinaPlayer.iconset"
    ICON_MASTER="$ICONSET_WORK/AppIconMaster.png"
    mkdir -p "$ICONSET_DIR"
    if [ -f "$ROOT_DIR/Scripts/generate_mac_icon.swift" ]; then
        swift "$ROOT_DIR/Scripts/generate_mac_icon.swift" "$SRC_RES_DIR/AppLogo.png" "$ICON_MASTER" || cp "$SRC_RES_DIR/AppLogo.png" "$ICON_MASTER"
    else
        cp "$SRC_RES_DIR/AppLogo.png" "$ICON_MASTER"
    fi
    sips -z 16 16     "$ICON_MASTER" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
    sips -z 32 32     "$ICON_MASTER" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
    sips -z 32 32     "$ICON_MASTER" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
    sips -z 64 64     "$ICON_MASTER" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
    sips -z 128 128   "$ICON_MASTER" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
    sips -z 256 256   "$ICON_MASTER" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
    sips -z 256 256   "$ICON_MASTER" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
    sips -z 512 512   "$ICON_MASTER" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
    sips -z 512 512   "$ICON_MASTER" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
    sips -z 1024 1024 "$ICON_MASTER" --out "$ICONSET_DIR/icon_512x512@2x.png" >/dev/null
    iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns" || true
    rm -rf "$ICONSET_WORK"
fi

printf "APPL????" > "$CONTENTS_DIR/PkgInfo"

cat > "$CONTENTS_DIR/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>FurinaPlayer</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.xeonstudio.furinaplayer.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>FurinaPlayer</string>
    <key>CFBundleDisplayName</key>
    <string>FurinaPlayer macOS</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${SHORT_VER}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUM}</string>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_DIR"
echo "Built Universal .app bundle at: $APP_DIR ($SHORT_VER.$BUILD_NUM)"
file "$MACOS_DIR/FurinaPlayer"
