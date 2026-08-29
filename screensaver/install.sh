#!/bin/bash
# 安装屏保到 ~/Library/Screen Savers，并把还在跑的旧实例踢掉
set -euo pipefail
cd "$(dirname "$0")"

NAME="AnimatedFace"
OUT="$NAME.saver"
DEST="$HOME/Library/Screen Savers"

[ -d "$OUT" ] || { echo "先跑 ./build.sh"; exit 1; }

mkdir -p "$DEST"
# 旧的 bundle 已经被宿主进程加载过了，dyld 不会重新读同名 image，必须先把宿主杀掉
pkill -f legacyScreenSaver >/dev/null 2>&1 || true
pkill -x ScreenSaverEngine >/dev/null 2>&1 || true
rm -rf "$DEST/$OUT"
cp -R "$OUT" "$DEST/"

echo "✓ 已安装到 $DEST/$OUT"
echo "  然后：系统设置 → 屏幕保护程序 → 其他 → Animated Face"
