#!/bin/sh
# Build Shipwright.app (release) into ./dist and optionally install to /Applications.
#   packaging/build_app.sh            → dist/Shipwright.app
#   packaging/build_app.sh --install  → also copies it to /Applications
set -e
cd "$(dirname "$0")/.."
swift build -c release --product Shipwright
BIN="$(swift build -c release --show-bin-path)/Shipwright"
APP=dist/Shipwright.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Shipwright"
cp App/Info.plist "$APP/Contents/Info.plist"
cp packaging/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
if [ "$1" = "--install" ]; then
  rm -rf /Applications/Shipwright.app
  cp -R "$APP" /Applications/Shipwright.app
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Shipwright.app
  echo "Installed /Applications/Shipwright.app"
fi
