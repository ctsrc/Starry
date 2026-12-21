#!/bin/bash
set -euo pipefail

APP="Starry.app"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"

swiftc main.swift CartoonStar.swift MIDIASCIICompiler.swift \
    -o "$APP/Contents/MacOS/Starry"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Starry</string>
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