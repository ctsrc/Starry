#!/bin/bash
# Builds Starry.app: compiles the MIDI source to .mid and builds the SwiftUI app.
set -euo pipefail

cd "$(dirname "$0")"

ROOT="$PWD"
BUILD="$ROOT/.build"
APP="$ROOT/Starry.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

SONG="$ROOT/twinkle_twinkle_little_star.txt"
SONG_MID="$RESOURCES/twinkle_twinkle_little_star.mid"

rm -rf "$APP" "$BUILD"
mkdir -p "$MACOS" "$RESOURCES" "$BUILD"
trap 'rm -rf "$BUILD"' EXIT

echo "==> Compiling MIDI compiler"
swiftc -O -parse-as-library \
    -o "$BUILD/CompileSong" \
    "$ROOT/MIDIASCIICompiler.swift" \
    "$ROOT/SongRenderer.swift" \
    "$ROOT/CompileSong.swift"

echo "==> Compiling song"
"$BUILD/CompileSong" "$SONG" "$SONG_MID"

echo "==> Compiling Starry"
swiftc -O \
    -o "$MACOS/Starry" \
    "$ROOT/main.swift" \
    "$ROOT/CartoonStar.swift" \
    "$ROOT/SongRenderer.swift"

echo "==> Rendering icon"
ICON_SVG="$ROOT/cartoon-star-icon.svg"
ICON_PNG="$BUILD/icon-1024.png"
if [ ! -f "$ICON_SVG" ]; then
    echo "error: cartoon-star-icon.svg not found next to build.sh" >&2
    exit 1
fi
if command -v rsvg-convert >/dev/null 2>&1; then
    rsvg-convert -w 1024 -h 1024 "$ICON_SVG" -o "$ICON_PNG"
else
    qlmanage -t -s 1024 -o "$BUILD" "$ICON_SVG" >/dev/null 2>&1 || true
    if [ -f "$BUILD/cartoon-star-icon.svg.png" ]; then
        mv "$BUILD/cartoon-star-icon.svg.png" "$ICON_PNG"
    fi
fi
if [ ! -f "$ICON_PNG" ]; then
    echo "error: failed to render $ICON_SVG to PNG" >&2
    exit 1
fi

ICONSET="$BUILD/Starry.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z $size $size "$ICON_PNG" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) "$ICON_PNG" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$RESOURCES/AppIcon.icns"

echo "==> Writing Info.plist"
cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Starry</string>
    <key>CFBundleIdentifier</key>
    <string>local.starry</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Starry</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

echo "==> Signing"
codesign --force --sign - "$APP"

echo "==> Built $APP"