#!/bin/bash
# 从 assets/wordpal-app-icon-1024.jpg 生成 assets/AppIcon.icns
set -euo pipefail
cd "$(dirname "$0")/.."

SRC="assets/wordpal-app-icon-1024.jpg"
OUT_DIR="assets"
ICONSET="$OUT_DIR/AppIcon.iconset"
ICNS="$OUT_DIR/AppIcon.icns"
PNG="$OUT_DIR/wordpal-app-icon-1024.png"

if [[ ! -f "$SRC" ]]; then
  echo "缺少源图: $SRC" >&2
  exit 1
fi

sips -s format png "$SRC" --out "$PNG" >/dev/null
rm -rf "$ICONSET"
mkdir -p "$ICONSET"

# macOS iconset 约定尺寸
declare -a SIZES=(16 32 128 256 512)
for s in "${SIZES[@]}"; do
  sips -z "$s" "$s" "$PNG" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  s2=$((s * 2))
  sips -z "$s2" "$s2" "$PNG" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
# 1024 仅作为 512@2x（上面已含）；再补官方常用的 256@2x 等已覆盖

iconutil -c icns "$ICONSET" -o "$ICNS"
rm -rf "$ICONSET"
echo "✅ $ICNS"
