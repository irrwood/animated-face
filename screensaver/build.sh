#!/bin/bash
# 编译 macOS 屏保：把 index.html 打进一个 .saver bundle
set -euo pipefail
cd "$(dirname "$0")"

NAME="AnimatedFace"
OUT="$NAME.saver"
MIN="macos13.0"

rm -rf "$OUT" build && mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources" build

# -Xlinker -bundle 是必须的：.saver 的可执行体要是 MH_BUNDLE。
# 光用 -emit-library 出来的是 MH_DYLIB，NSBundle 取不到 principalClass，屏保加载不起来。
echo "→ 编译 Swift（arm64 + x86_64 通用二进制）"
for A in arm64 x86_64; do
  swiftc -emit-library -Xlinker -bundle -target "$A-apple-$MIN" \
    -module-name "$NAME" \
    -framework ScreenSaver -framework WebKit -framework AppKit \
    -o "build/$NAME-$A" \
    src/AnimatedFaceView.swift
done
lipo -create "build/$NAME-arm64" "build/$NAME-x86_64" -output "$OUT/Contents/MacOS/$NAME"

echo "→ 打包资源"
cp ../index.html "$OUT/Contents/Resources/index.html"
cp Info.plist "$OUT/Contents/Info.plist"

echo "→ 自签名（未签名的 bundle 在新版 macOS 上会被拒绝加载）"
codesign --force --sign - --timestamp=none "$OUT"

echo "→ 检查"
file "$OUT/Contents/MacOS/$NAME" | sed 's/^/  /'
otool -hv "$OUT/Contents/MacOS/$NAME" | awk '/BUNDLE|DYLIB/ {print "  filetype: "$5}'
codesign -dv "$OUT" 2>&1 | sed -n 's/^/  /p'

echo "✓ 完成：$(pwd)/$OUT"
echo "  安装：./install.sh   （或 cp -R $OUT ~/Library/Screen\\ Savers/）"
