#!/bin/sh
# Build "Install Shipwright.app" (with Shipwright.app inside it) and a DMG to hand out.
#   packaging/build_installer.sh             → this Mac's architecture
#   packaging/build_installer.sh --release   → universal (Apple Silicon + Intel)
# Output: dist/Install Shipwright.app and dist/Shipwright-<version>.dmg
set -e
cd "$(dirname "$0")/.."
if [ "$1" = "--release" ]; then
  packaging/build_app.sh --release >/dev/null
  swift build -c release --product ShipwrightInstaller --arch arm64 --arch x86_64
  BIN=".build/apple/Products/Release/ShipwrightInstaller"
else
  packaging/build_app.sh >/dev/null
  swift build -c release --product ShipwrightInstaller
  BIN="$(swift build -c release --show-bin-path)/ShipwrightInstaller"
fi
VER=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" App/Info.plist)
BUILD=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" App/Info.plist)
INST="dist/Install Shipwright.app"
rm -rf "$INST"
mkdir -p "$INST/Contents/MacOS" "$INST/Contents/Resources"
cp "$BIN" "$INST/Contents/MacOS/ShipwrightInstaller"
# drop debug symbols: they embed this Mac's build paths (/Users/<name>/…)
strip -S -x "$INST/Contents/MacOS/ShipwrightInstaller" 2>/dev/null
cp Installer/Info.plist "$INST/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $VER" -c "Set CFBundleVersion $BUILD" "$INST/Contents/Info.plist"
cp packaging/AppIcon.icns "$INST/Contents/Resources/AppIcon.icns"
ditto dist/Shipwright.app "$INST/Contents/Resources/Shipwright.app"
codesign --force --sign - "$INST/Contents/Resources/Shipwright.app" >/dev/null
codesign --force --sign - "$INST" >/dev/null
echo "Built $INST ($(lipo -archs "$INST/Contents/MacOS/ShipwrightInstaller"))"

STAGE=$(mktemp -d)
ditto "$INST" "$STAGE/Install Shipwright.app"
DMG="dist/Shipwright-$VER.dmg"
rm -f "$DMG"
hdiutil create -quiet -volname "Shipwright $VER" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$DMG"
rm -rf "${STAGE:?}"
shasum -a 256 "$DMG"
echo "Packaged $DMG"
