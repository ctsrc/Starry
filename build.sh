#!/bin/bash
set -euo pipefail

APP="Starry.app"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ICON_SVG="$SCRIPT_DIR/cartoon-star-icon.svg"

if [[ ! -f "$ICON_SVG" ]]; then
    echo "error: cartoon-star-icon.svg not found next to build.sh" >&2
    exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"

swiftc main.swift CartoonStar.swift MIDIASCIICompiler.swift \
    -o "$APP/Contents/MacOS/Starry"

# Render an SVG to a square PNG. Uses rsvg-convert (brew install librsvg)
# when available for the best quality, otherwise falls back to the
# built-in QuickLook renderer, which ships with macOS.
render_svg_to_png() {
    local svg="$1" out="$2" size="$3"
    if command -v rsvg-convert >/dev/null 2>&1; then
        rsvg-convert -w "$size" -h "$size" "$svg" -o "$out"
    else
        mkdir -p "$WORK/ql"
        qlmanage -t -s "$size" -o "$WORK/ql" "$svg" >/dev/null 2>&1
        mv "$WORK/ql/$(basename "$svg").png" "$out"
    fi
}

# Build the icon set. Each base size gets a 1x and a 2x image.
MASTER="$WORK/icon_1024.png"
render_svg_to_png "$ICON_SVG" "$MASTER" 1024

ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET"
for base in 16 32 128 256 512; do
    double=$((base * 2))
    sips -z "$base" "$base" "$MASTER" --out "$ICONSET/icon_${base}x${base}.png" >/dev/null
    sips -z "$double" "$double" "$MASTER" --out "$ICONSET/icon_${base}x${base}@2x.png" >/dev/null
done

iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Starry</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.example.starry</string>
    <key>CFBundleName</key>
    <string>Starry</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

# Ship the MIDI ASCII source next to the executable so Bundle.main can find it.
if [[ ! -f "$SCRIPT_DIR/twinkle_twinkle_little_star.txt" ]]; then
    echo "error: twinkle_twinkle_little_star.txt not found next to build.sh" >&2
    exit 1
fi
cp "$SCRIPT_DIR/twinkle_twinkle_little_star.txt" "$APP/Contents/Resources/"

# Ad-hoc signature so the bundle is valid when run locally
codesign --force --sign - "$APP"

echo "Built $APP"
