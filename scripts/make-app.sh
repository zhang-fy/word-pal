#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP="build/WordPal.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/WordPal "$APP/Contents/MacOS/WordPal"
cp scripts/Info.plist "$APP/Contents/Info.plist"
if [[ ! -f assets/AppIcon.icns ]]; then
  bash scripts/build-icns.sh
fi
cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"
echo "✅ $APP"
