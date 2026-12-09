#!/bin/bash
# 生成可拖到「应用程序」安装的 DMG
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' scripts/Info.plist 2>/dev/null || echo '0.1.0')"
APP_BUNDLE="WordPal.app"
VOL_NAME="单词本 WordPal"
DMG_NAME="WordPal-${VERSION}.dmg"
STAGE="build/dmg-stage"
MOUNT="build/dmg-mount"
RW_DMG="build/.WordPal-rw.dmg"
FINAL_DMG="build/${DMG_NAME}"

bash scripts/make-app.sh
test -d "build/${APP_BUNDLE}"

# 清理旧挂载 / 产物
if mount | grep -q " on $(pwd)/${MOUNT} "; then
  hdiutil detach "$MOUNT" -force || true
fi
rm -rf "$STAGE" "$MOUNT" "$RW_DMG" "$FINAL_DMG"
mkdir -p "$STAGE" "$MOUNT"

ditto "build/${APP_BUNDLE}" "$STAGE/${APP_BUNDLE}"
ln -s /Applications "$STAGE/Applications"
if [[ -f assets/AppIcon.icns ]]; then
  cp assets/AppIcon.icns "$STAGE/.VolumeIcon.icns"
fi

hdiutil create \
  -srcfolder "$STAGE" \
  -volname "$VOL_NAME" \
  -fs HFS+ \
  -format UDRW \
  -ov \
  "$RW_DMG"

hdiutil attach -readwrite -noverify -noautoopen -mountpoint "$MOUNT" "$RW_DMG" >/dev/null

if [[ -f "$MOUNT/.VolumeIcon.icns" ]]; then
  if command -v SetFile >/dev/null 2>&1; then
    SetFile -a C "$MOUNT" || true
  fi
fi

# 通过 /Volumes 名打开 Finder 窗口并摆图标（mountpoint 挂载时卷名仍是 VOL_NAME）
osascript <<EOF || true
tell application "Finder"
  try
    tell disk "$VOL_NAME"
      open
      set current view of container window to icon view
      set toolbar visible of container window to false
      set statusbar visible of container window to false
      set the bounds of container window to {200, 120, 840, 520}
      set viewOptions to the icon view options of container window
      set arrangement of viewOptions to not arranged
      set icon size of viewOptions to 96
      set position of item "$APP_BUNDLE" of container window to {160, 200}
      set position of item "Applications" of container window to {480, 200}
      update without registering applications
      delay 0.8
      close
    end tell
  end try
end tell
EOF

sync
hdiutil detach "$MOUNT" -quiet || hdiutil detach "$MOUNT" -force
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$FINAL_DMG"
rm -f "$RW_DMG"
rm -rf "$STAGE" "$MOUNT"

echo "✅ $FINAL_DMG"
echo "   双击打开后，将 WordPal.app 拖到 Applications 即可安装。"
