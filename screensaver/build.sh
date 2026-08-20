#!/bin/bash
# 编译 macOS 屏保：把 index.html 打进一个 .saver bundle
set -euo pipefail
cd "$(dirname "$0")"

NAME="AnimatedFace"
OUT="$NAME.saver"
MIN="macos13.0"
ARCHS="-target arm64-apple-$MIN"                     # Intel 机器改成 x86_64-apple-$MIN

rm -rf "$OUT" build && mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources" build

echo "→ 编译 Swift"
swiftc -emit-library $ARCHS \
  -module-name "$NAME" \
  -framework ScreenSaver -framework WebKit -framework AppKit \
  -o "$OUT/Contents/MacOS/$NAME" \
  src/AnimatedFaceView.swift

echo "→ 打包资源"
cp ../index.html "$OUT/Contents/Resources/index.html"
cp Info.plist "$OUT/Contents/Info.plist"

echo "→ 自签名（未签名的 bundle 在新版 macOS 上会被拒绝加载）"
codesign --force --deep --sign - "$OUT" 2>/dev/null || echo "  (跳过签名)"

echo "✓ 完成：$(pwd)/$OUT"
echo "  安装：cp -R $OUT ~/Library/Screen\\ Savers/"
