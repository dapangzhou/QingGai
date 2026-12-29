#!/bin/bash
# Optional 30-minute offscreen run. Write only to a new directory.
set -euo pipefail
cd "$(dirname "$0")/.."
d="${1:-验收/soak-$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$(dirname "$d")"
mkdir -m 700 "$d"
tmp=$(mktemp -d)
pid=''
cleanup_soak() {
    if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; fi
    rm -rf "$tmp"
}
trap cleanup_soak EXIT
swiftc -swift-version 5 -D QINGGAI_TEST -parse-as-library -whole-module-optimization -O Sources/*.swift Tests/SoakChecks.swift -o "$tmp/soak"
"$tmp/soak" > "$d/cycles.txt" 2>&1 &
pid=$!
while kill -0 "$pid" 2>/dev/null; do
    ps -p "$pid" -o etime=,%cpu=,rss=,time= >> "$d/monitor.txt" || break
    sleep 5
done
wait "$pid"
pid=''
tail -2 "$d/cycles.txt"
