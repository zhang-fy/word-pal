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

# 预设伙伴：assets/Pets/<包名>/ → Resources/Pets/<包名>/
if [[ -d assets/Pets ]]; then
  mkdir -p "$APP/Contents/Resources/Pets"
  shopt -s nullglob
  for pack in assets/Pets/*/; do
    name="$(basename "$pack")"
    # 跳过无 pet.json 的目录（如仅放说明的占位）
    if [[ ! -f "${pack}pet.json" ]]; then
      echo "⚠️ 跳过无 pet.json 的目录: Pets/${name}"
      continue
    fi
    ditto "$pack" "$APP/Contents/Resources/Pets/${name}"
    echo "🐾 已打包预设: ${name}"
  done
  shopt -u nullglob
fi

codesign --force --sign - "$APP"
echo "✅ $APP"
