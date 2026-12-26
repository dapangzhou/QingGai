#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dst="${1:-$PWD/build/轻改 3.1 动画实验室.app}"
if [[ -e "$dst" ]]; then echo "已有同名文件，请另选输出路径"; exit 1; fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
out="$tmp/轻改 3.1 动画实验室.app"
p="$out/Contents"
mkdir -p "$p/MacOS" "$p/Resources" "$tmp/Icon.iconset" "$(dirname "$dst")"
cp Info.plist "$p"
plutil -lint "$p/Info.plist"
swift Icon.swift "$tmp/Icon.iconset"
iconutil -c icns "$tmp/Icon.iconset" -o "$p/Resources/MotionLab.icns"
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -parse-as-library -O -whole-module-optimization Sources/*.swift Tests/*.swift -o "$p/MacOS/MotionLab"
codesign --force --sign - --timestamp=none --identifier local.qinggai.motionlab "$out"
codesign --verify --strict "$out"
mv "$out" "$dst"
echo "$dst"
