#!/bin/bash
# Builds build/Encore.app with the Command Line Tools' swiftc (no Xcode needed).
set -euo pipefail
cd "$(dirname "$0")"
app=build/Encore.app
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# Universal binary: Apple Silicon + Intel
tmp=build/obj; mkdir -p "$tmp"
for arch in arm64 x86_64; do
  swiftc -O -target $arch-apple-macos13.0 -swift-version 5 \
    -framework AppKit -framework SwiftUI -framework ServiceManagement \
    Sources/*.swift -o "$tmp/Encore-$arch"
done
lipo -create "$tmp/Encore-arm64" "$tmp/Encore-x86_64" -output "$app/Contents/MacOS/Encore"
cat > "$app/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Encore</string>
  <key>CFBundleDisplayName</key><string>Encore</string>
  <key>CFBundleIdentifier</key><string>app.encore.menubar</string>
  <key>NSHumanReadableCopyright</key><string>Personal project. Not affiliated with Spotify.</string>
  <key>CFBundleExecutable</key><string>Encore</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSAppleEventsUsageDescription</key><string>Encore controls Spotify playback from the menu bar.</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PL
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$app/Contents/Resources/"
codesign --force --sign - "$app" >/dev/null 2>&1
echo "built $app"
