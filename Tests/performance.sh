#!/bin/bash
# Optional baseline is a trusted source directory, e.g. a clean checkout of the previous release.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
suite="$PWD/Tests/PerformanceChecks.swift"
compile_checks() (
    cd "$1"
    swiftc -swift-version 5 -target arm64-apple-macosx14.0 -D QINGGAI_TEST -parse-as-library \
        -whole-module-optimization -O Sources/{Engine,Context,Policy,Audit,Services,ModelAPI,V4Core,Comparison}.swift \
        "$suite" -o "$tmp/$2"
)
if [[ -n "${1:-}" ]]; then compile_checks "$1" baseline; fi
compile_checks . current
echo 'Measurements in milliseconds'
for n in 1 2 3 4 5; do
    for side in baseline current; do
        if [[ -x "$tmp/$side" ]]; then
            "$tmp/$side" | awk -v side="$side" -v n="$n" '{print side,n,$0}'
        fi
    done
done
