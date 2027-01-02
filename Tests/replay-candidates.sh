#!/bin/bash
# Optional, run manually. Pass a trusted Build 26 source root and the original synthetic JSON.
# Only JSON goes to stdout. Redirect it to keep all stage outputs, including unresolved cases.
set -euo pipefail
umask 077
unset CDPATH
if [[ $# != 2 || ! -d "$1/Sources" || ! -f "$2" ]]; then
    echo '用法：Tests/replay-candidates.sh <Build26源码根目录> <Build26对照记录.json>' >&2
    exit 2
fi
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
base=$(cd -- "$1" && pwd -P)
current=$(cd -- "$here/.." && pwd -P)
archive=$2
[[ "$archive" = /* ]] || archive="$PWD/$archive"
core=(Sources/{Engine,Context,Policy,Audit,Services,ModelAPI,V4Core}.swift)
core_sha() (
    cd -- "$1"
    shasum -a 256 "${core[@]}" | shasum -a 256 | cut -d ' ' -f 1
)
expected=c2c218458b4273d37e42e5f256338729968e1e552aacd027cd6a52d03fc99dbc
if [[ "$(shasum -a 256 < "$archive" | cut -d ' ' -f 1)" != "$expected" ]]; then
    echo '对照记录校验失败，请使用 Build 26 交付版的原始 JSON。' >&2
    exit 1
fi
old_sha=$(core_sha "$base")
new_sha=$(core_sha "$current")
if [[ "$old_sha" != 886f1e68f4ac754dbe034370a9cc95b4df605b897d10b40953271e597f310477 ]]; then
    echo 'Build 26 基线源码校验失败，请检查所选目录。' >&2
    exit 1
fi
parent=$(cd -- "${TMPDIR:-/tmp}" && pwd -P)
tmp=$(mktemp -d "$parent/QingGai-replay.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
export TMPDIR="$tmp/"
replay_build() (
    cd -- "$1"
    local name=$2
    mkdir "$tmp/home-$name"
    swiftc -j 1 -swift-version 5 -target arm64-apple-macosx14.0 -D QINGGAI_TEST \
        -module-cache-path "$tmp/modules" -parse-as-library -whole-module-optimization -Onone \
        "${core[@]}" "$here/ReplayCandidates.swift" -o "$tmp/$name"
    HOME="$tmp/home-$name" CFFIXED_USER_HOME="$tmp/home-$name" \
        "$tmp/$name" "$archive" > "$tmp/$name.json"
)
replay_build "$base" B26
replay_build "$current" B27
python3 -I -B "$here/replay_summary.py" "$tmp/B26.json" "$tmp/B27.json" "$old_sha" "$new_sha"
