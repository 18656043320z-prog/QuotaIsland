#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
name=额度岛
binary=QuotaIsland
out="$PWD/build/$name.app"
if [[ -e "$out" ]]; then
    echo "已存在 $out，请先移走旧构建再试。" >&2
    exit 1
fi
stage="$(mktemp -d "${TMPDIR:-/tmp}/$binary.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build
cp -X Info.plist "$app/Contents/Info.plist"
xcrun swiftc -swift-version 5 -O -module-cache-path "$stage/Modules" Sources/*.swift -o "$app/Contents/MacOS/$binary"

codesign --force --sign - "$app"
codesign --verify --strict "$app"
mv "$app" "$out"
echo "完成 $out"
