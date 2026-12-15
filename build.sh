#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
dst="$PWD/build/歇一会.app"
mkdir -p "$tmp/Rest.iconset" "$dst/Contents/MacOS" "$dst/Contents/Resources"
swift Tools/Icon.swift "$tmp/Rest.iconset"
iconutil -c icns "$tmp/Rest.iconset" -o "$dst/Contents/Resources/Rest.icns"
plutil -lint Resources/Info.plist
cp Resources/Info.plist "$dst/Contents/"
cp Resources/{watch.py,completed.sql,antigravity.sql,final-step.sql,Pause.js} "$dst/Contents/Resources/"
swiftc -O -target arm64-apple-macosx14.0 Sources/*.swift -o "$dst/Contents/MacOS/RestBreak"
codesign --force --sign - "$dst"
codesign --verify --strict "$dst"
echo "已构建 $dst"
