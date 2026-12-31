#!/bin/bash
# Builds "Blur Grain.app" with the command-line Swift toolchain only (no Xcode project).
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Blur Grain.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -parse-as-library \
  -target "$(uname -m)-apple-macosx13.0" \
  -o "$APP/Contents/MacOS/BlurGrain" \
  Sources/*.swift

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Blur Grain</string>
  <key>CFBundleDisplayName</key><string>Blur Grain</string>
  <key>CFBundleIdentifier</key><string>local.blurgrain.app</string>
  <key>CFBundleExecutable</key><string>BlurGrain</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

# Ad-hoc sign so macOS will run it locally.
codesign --force --sign - "$APP" >/dev/null
echo "Built: $APP"
echo "Run:   open \"$APP\""
