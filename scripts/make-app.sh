#!/bin/sh
# Builds MTPBrowser in release mode and wraps it into "MTP Browser.app" (ad-hoc signed,
# not sandboxed — a sandboxed build would need the com.apple.security.device.usb entitlement).
# The app is universal (Apple silicon + Intel) by default; ARCHS=arm64 builds one architecture.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${CONFIG:-release}"
ARCHS="${ARCHS:-arm64 x86_64}"
APP="$ROOT/MTP Browser.app"

cd "$ROOT"
ARCH_FLAGS=""
for arch in $ARCHS; do ARCH_FLAGS="$ARCH_FLAGS --arch $arch"; done
# shellcheck disable=SC2086  # ARCH_FLAGS is meant to split into separate arguments
swift build -c "$CONFIG" $ARCH_FLAGS --product MTPBrowser
# shellcheck disable=SC2086
BIN="$(swift build -c "$CONFIG" $ARCH_FLAGS --show-bin-path)/MTPBrowser"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MTPBrowser"

# App icon and logo, rendered from Sources/MTPBrowser/Resources/logo.svg.
LOGO="$ROOT/Sources/MTPBrowser/Resources/logo.svg"
ICONSET="$(mktemp -d)/AppIcon.iconset"
swift "$ROOT/scripts/render-icon.swift" "$LOGO" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET")"
cp "$LOGO" "$APP/Contents/Resources/logo.svg"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>                <string>MTP Browser</string>
    <key>CFBundleDisplayName</key>         <string>MTP Browser</string>
    <key>CFBundleIdentifier</key>          <string>rebel.gloomy.MTPBrowser</string>
    <key>CFBundleExecutable</key>          <string>MTPBrowser</string>
    <key>CFBundleIconFile</key>            <string>AppIcon</string>
    <key>CFBundlePackageType</key>         <string>APPL</string>
    <key>CFBundleShortVersionString</key>  <string>1.0</string>
    <key>CFBundleVersion</key>             <string>1</string>
    <key>LSMinimumSystemVersion</key>      <string>15.0</string>
    <key>LSApplicationCategoryType</key>   <string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key>     <true/>
    <key>NSPrincipalClass</key>            <string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $APP"
