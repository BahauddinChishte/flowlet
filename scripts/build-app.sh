#!/usr/bin/env bash
# Builds Flowlet.app (universal, ad-hoc signed) into ./build
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:-0.1.0}"
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Flowlet"
# Assemble + sign outside synced folders (iCloud adds metadata that breaks codesign).
STAGE="$(mktemp -d)"
APP="$STAGE/Flowlet.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Flowlet"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Flowlet</string>
  <key>CFBundleDisplayName</key><string>Flowlet</string>
  <key>CFBundleIdentifier</key><string>dev.flowlet.app</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>Flowlet</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Flowlet reads your browser's current tab during focus sessions to block distracting sites you chose.</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>dev.flowlet.app</string>
    <key>CFBundleURLSchemes</key><array><string>flowlet</string></array>
  </dict></array>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
</dict></plist>
PLIST
xattr -cr "$APP"
codesign --force --deep --sign - "$APP"
mkdir -p build && rm -rf build/Flowlet.app
ditto --norsrc --noextattr "$APP" build/Flowlet.app
rm -rf "$STAGE"
echo "Built build/Flowlet.app"
