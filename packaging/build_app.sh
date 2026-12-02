#!/bin/sh
# Build Shipwright.app into ./dist.
#   packaging/build_app.sh            → dist/Shipwright.app (this Mac's architecture)
#   packaging/build_app.sh --install  → also copies it to /Applications
#   packaging/build_app.sh --release  → universal (Apple Silicon + Intel) app, zipped as
#                                       dist/Shipwright-<version>.zip for a GitHub release
set -e
cd "$(dirname "$0")/.."
if [ "$1" = "--release" ]; then
  swift build -c release --product Shipwright --arch arm64 --arch x86_64
  BIN=".build/apple/Products/Release/Shipwright"
else
  swift build -c release --product Shipwright
  BIN="$(swift build -c release --show-bin-path)/Shipwright"
fi
APP=dist/Shipwright.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Shipwright"
# drop debug symbols: they embed this Mac's build paths (/Users/<name>/…)
strip -S -x "$APP/Contents/MacOS/Shipwright" 2>/dev/null
cp App/Info.plist "$APP/Contents/Info.plist"
cp packaging/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/Shipwright"))"
if [ "$1" = "--install" ]; then
  rm -rf /Applications/Shipwright.app
  cp -R "$APP" /Applications/Shipwright.app
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Shipwright.app
  echo "Installed /Applications/Shipwright.app"
fi
if [ "$1" = "--release" ]; then
  VER=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" App/Info.plist)
  ZIP="dist/Shipwright-$VER.zip"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  shasum -a 256 "$ZIP"
  echo "Packaged $ZIP"
fi
