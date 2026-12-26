#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -D FILM -parse-as-library -O -whole-module-optimization Sources/*.swift Tests/*.swift -o "$tmp/Film"
"$tmp/Film" --verify --film | ffmpeg -v error -n -f rawvideo -pix_fmt rgba -video_size 1640x480 -framerate 60 -i pipe:0 -c:v libx264 -pix_fmt yuv420p -crf 16 -movflags +faststart "$1"
