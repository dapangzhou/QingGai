#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-$PWD/build/轻改.app}"
if [[ -e "$out" || -L "$out" ]]; then
    echo "目标已存在，未覆盖。请另选输出路径。" >&2
    exit 2
fi
base=${TMPDIR:-/tmp}
tmp="$(mktemp -d "${base%/}/QingGai-build.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
p="$tmp/轻改.app/Contents"
mkdir -p "$tmp/Icon.iconset" "$p/MacOS" "$p/Resources" "$(dirname "$out")"
cp Info.plist "$p/Info.plist"
identifier=local.qinggai.chatprompt
if [[ "${QINGGAI_CANDIDATE:-0}" == 1 ]]; then
    identifier="$identifier.candidate"
    plutil -replace CFBundleIdentifier -string "$identifier" "$p/Info.plist"
    plutil -replace CFBundleDisplayName -string "轻改 4 候选" "$p/Info.plist"
    plutil -replace CFBundleName -string "轻改 4 候选" "$p/Info.plist"
    plutil -replace NSServices.0.NSMenuItem.default -string "轻改 4 · 打开选区" "$p/Info.plist"
    plutil -replace NSServices.1.NSMenuItem.default -string "轻改 4 经典版 · 打开选区" "$p/Info.plist"
    for index in 0 1; do
        plutil -replace "NSServices.$index.NSPortName" -string "轻改 4 候选" "$p/Info.plist"
    done
fi
plutil -lint "$p/Info.plist"
swift Icon.swift "$tmp/Icon.iconset"
iconutil -c icns "$tmp/Icon.iconset" -o "$p/Resources/QingGai.icns"
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -parse-as-library -O -whole-module-optimization Sources/*.swift -o "$p/MacOS/QingGai"
identity="${QINGGAI_SIGN_ID:--}"
codesign --force --sign "$identity" --identifier "$identifier" --timestamp=none "$tmp/轻改.app"
codesign --verify --strict --verbose=2 "$tmp/轻改.app"
if [ -e "$out" ]; then echo "目标已存在，未覆盖。请另选输出路径。"; exit 2; fi
mv "$tmp/轻改.app" "$out"
echo "$out"
